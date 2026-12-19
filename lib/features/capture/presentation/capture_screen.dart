import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:qr_flutter/qr_flutter.dart';

import '../../../domain/printing/printer_adapter.dart';
import '../../../domain/processing/image_processor.dart';

import 'package:uuid/uuid.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../app/router/app_router.dart';
import '../../../core/design_system/app_colors.dart';
import '../../../core/design_system/app_spacing.dart';
import '../../../core/logging/studio_logger.dart';
import '../../../core/storage/media_storage_service.dart';
import '../../../domain/camera/camera_driver.dart';
import '../../../domain/capture/capture_models.dart';
import '../../../domain/capture/capture_shutdown_coordinator.dart';
import '../../../domain/capture/session_lifecycle_manager.dart';
import '../../../domain/events/event_models.dart';
import '../../../hardware/camera/mobile_camera_driver.dart';
import '../../events/application/event_controller.dart';
import '../../../domain/templates/template_catalog.dart';
import '../../../domain/templates/template_models.dart';
import '../../../domain/templates/template_overlay_assets.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({this.isGuestMode = false, super.key});

  final bool isGuestMode;

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen>
    with WidgetsBindingObserver {
  final _uuid = const Uuid();
  final List<StoredMediaFile> _photos = [];
  final List<String> _captureIds = [];
  CameraDeviceInfo? _selectedCamera;
  String? _sessionId;
  int? _sessionTargetShotCount;
  bool _restoringSession = false;
  String? _error;
  int _countdown = 0;
  int _retakesUsed = 0;
  bool _connecting = false;
  bool _capturing = false;
  bool _recording = false;
  bool _stoppingRecording = false;
  int _recordingElapsedSeconds = 0;
  Timer? _recordingTickTimer;
  Timer? _maxRecordingTimer;
  bool _countdownCancelled = false;
  Completer<void>? _countdownWaiter;
  Timer? _countdownTimer;
  bool _audioEnabled = false;
  bool _audioPermissionDenied = false;
  String? _cameraWarning;
  StoredMediaFile? _savedVideo;
  VideoRecordingOutcome? _videoOutcome;
  String? _videoDiagnosticDetail;
  VideoRecoveryRecord? _recoveredVideoSession;
  CameraQualityPreset _selectedQualityPreset = CameraQualityPreset.veryHigh;
  StreamSubscription<CameraHealthSnapshot>? _cameraStatusSub;
  final CaptureShutdownCoordinator _shutdownCoordinator =
      CaptureShutdownCoordinator();
  bool _isDisposed = false;
  bool _autoSequenceActive = false;
  bool _showFlash = false;
  String _sequencePrompt = 'Look at the camera and get ready to pose';
  bool _sessionPersisted = false;
  TemplateDefinition? _sessionTemplate;
  bool _composing = false;
  String? _compositionPath;
  String? _compositionRelativePath;
  String? _originalCompositionPath;
  final List<EditRecipe> _guestPhotoRecipes = [];
  int _selectedGuestPhotoIndex = 0;
  bool _showBefore = false;
  bool _sharing = false;
  bool _printing = false;
  bool _filtering = false;
  String _selectedGuestFilter = 'none';
  double _guestBrightness = 0;
  double _guestContrast = 1;
  double _guestSaturation = 1;
  double _guestWarmth = 0;
  bool _showCompletion = false;
  Timer? _completionTimer;

  MobileCameraDriver get _driver => ref.read(mobileCameraDriverProvider);

  bool get _isBusy =>
      _connecting ||
      _capturing ||
      _recording ||
      _stoppingRecording ||
      _autoSequenceActive ||
      _composing ||
      _filtering ||
      _printing ||
      _sharing;

  bool _isVideoMode(StudioEvent event) =>
      event.settings.experienceMode == ExperienceMode.video;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cameraStatusSub = _driver.statusStream.listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _audioEnabled = snapshot.isAudioEnabled;
        _audioPermissionDenied = snapshot.audioPermissionDenied;
        _cameraWarning = snapshot.warningMessage;
        if (snapshot.status == CameraConnectionStatus.ready) {
          _selectedQualityPreset = snapshot.qualityPreset;
        }
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _restoreRequestedSession();
      if (mounted && _recoveredVideoSession == null) {
        await _connectCamera();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_handleLifecyclePause());
    } else if (state == AppLifecycleState.resumed &&
        _recoveredVideoSession == null &&
        _selectedCamera != null &&
        !_shutdownCoordinator.isShuttingDown &&
        !_recording &&
        !_stoppingRecording &&
        !_capturing) {
      unawaited(_connectCamera(preferred: _selectedCamera));
    }
  }

  void _cancelCountdown() {
    _countdownCancelled = true;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final waiter = _countdownWaiter;
    _countdownWaiter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
    if (mounted && _countdown != 0) {
      setState(() => _countdown = 0);
    }
  }

  Future<bool> _delayCancellable(Duration duration) async {
    if (_countdownCancelled || !mounted) return false;
    final completer = Completer<void>();
    _countdownWaiter = completer;
    _countdownTimer = Timer(duration, () {
      if (!completer.isCompleted) completer.complete();
    });
    await completer.future;
    _countdownTimer = null;
    if (identical(_countdownWaiter, completer)) _countdownWaiter = null;
    return !_countdownCancelled && mounted;
  }

  Future<bool> _runCountdown(int seconds) async {
    _countdownCancelled = false;
    for (var remaining = seconds; remaining > 0; remaining--) {
      if (_countdownCancelled || !mounted) return false;
      setState(() => _countdown = remaining);
      final completed = await _delayCancellable(const Duration(seconds: 1));
      if (!completed) return false;
    }
    if (mounted) setState(() => _countdown = 0);
    return !_countdownCancelled && mounted;
  }

  Future<void> _handleLifecyclePause({
    MobileCameraDriver? capturedDriver,
    StudioEvent? capturedEvent,
    String? capturedSessionId,
    bool? capturedSessionPersisted,
    bool fromDispose = false,
  }) {
    final driver = capturedDriver ?? _driver;
    final event =
        capturedEvent ?? ref.read(eventControllerProvider).activeEvent;
    final sessionId = capturedSessionId ?? _sessionId;
    final sessionPersisted = capturedSessionPersisted ?? _sessionPersisted;
    final lifecycle = ref.read(sessionLifecycleManagerProvider);
    final logger = ref.read(studioLoggerProvider);
    final wasRecording = _recording || driver.isRecordingVideo;

    _cancelCountdown();
    _recordingTickTimer?.cancel();
    _recordingTickTimer = null;
    _maxRecordingTimer?.cancel();
    _maxRecordingTimer = null;

    return _shutdownCoordinator.coordinateShutdown(
      isRecording: wasRecording,
      driver: driver,
      finalizeRecording: () async {
        if (event == null || sessionId == null) {
          logger.error(
            'Capture',
            'Active video recording detected during ${fromDispose ? 'dispose' : 'lifecycle pause'} without event/session context.',
          );
          return VideoRecordingOutcome.unrecoverableFailed;
        }
        return _stopVideoRecording(
          event,
          interrupted: true,
          capturedDriver: driver,
          capturedLifecycle: lifecycle,
          capturedLogger: logger,
          capturedSessionId: sessionId,
          capturedSessionPersisted: sessionPersisted,
        );
      },
      onDisconnectBlocked: (diagnostic) async {
        logger.error(
          'Capture',
          'Camera disconnect deferred because recording could not be finalised safely (${fromDispose ? 'dispose' : 'lifecycle pause'}): $diagnostic',
        );
        if (sessionPersisted && event != null && sessionId != null) {
          try {
            await lifecycle.markInterrupted(
              eventId: event.id,
              sessionId: sessionId,
            );
          } catch (_) {}
        }
      },
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cameraStatusSub?.cancel();
    _cancelCountdown();
    _recordingTickTimer?.cancel();
    _maxRecordingTimer?.cancel();
    _completionTimer?.cancel();
    // Capture references before super.dispose() so shutdown never reads ref
    // after teardown and never silently aborts an active recording.
    final driver = _driver;
    final event = ref.read(eventControllerProvider).activeEvent;
    final sessionId = _sessionId;
    final sessionPersisted = _sessionPersisted;
    unawaited(
      _handleLifecyclePause(
        capturedDriver: driver,
        capturedEvent: event,
        capturedSessionId: sessionId,
        capturedSessionPersisted: sessionPersisted,
        fromDispose: true,
      ),
    );
    super.dispose();
  }

  Future<void> _restoreRequestedSession() async {
    final requestedId = GoRouterState.of(context)
        .uri
        .queryParameters['resumeSession'];
    if (requestedId == null || requestedId.isEmpty) return;
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null) {
      if (mounted)
        setState(
          () => _error =
              'Select the event that owns this session before resuming it.',
        );
      return;
    }
    if (mounted)
      setState(() {
        _restoringSession = true;
        _error = null;
      });
    try {
      final db = ref.read(studioDatabaseProvider);
      final sessionRows = await db
          .customSelect(
            'SELECT id, event_id, session_type, template_id, target_shot_count, state, final_composition_path FROM sessions WHERE id = ? AND event_id = ? AND state = ? LIMIT 1',
            variables: [
              Variable.withString(requestedId),
              Variable.withString(event.id),
              Variable.withString('interrupted'),
            ],
          )
          .get();
      if (sessionRows.isEmpty) {
        throw StateError(
          'This interrupted session is no longer available in the active event.',
        );
      }
      final session = sessionRows.single;
      if (session.read<String>('session_type') == 'video') {
        final record = await ref
            .read(sessionLifecycleManagerProvider)
            .getInterruptedVideoSession(
              eventId: event.id,
              sessionId: requestedId,
            );
        if (!mounted) return;
        setState(() {
          _sessionId = requestedId;
          _sessionPersisted = true;
          _recoveredVideoSession = record;
          _videoOutcome = record.outcome;
          _restoringSession = false;
          _error = null;
        });
        return;
      }
      final targetCount = session.read<int>('target_shot_count');
      final templateId = session.readNullable<String>('template_id');
      if (templateId == null)
        throw StateError(
          'The original session template is missing. The session cannot be resumed safely.',
        );
      final templates = await ref
          .read(templateRepositoryProvider)
          .listForEvent(event.id);
      TemplateDefinition? template;
      for (final item in templates) {
        if (item.id == templateId && item.eventId == event.id) {
          template = item;
          break;
        }
      }
      if (template == null || template.photoSlots.length != targetCount) {
        throw StateError(
          'The original event template is unavailable or no longer matches this session.',
        );
      }
      final rows = await db
          .customSelect(
            'SELECT id, sequence_index, original_path, byte_size, checksum_sha256, edit_recipe_json FROM captures WHERE session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1 ORDER BY sequence_index ASC',
            variables: [
              Variable.withString(requestedId),
              Variable.withString(event.id),
              Variable.withString('photo'),
            ],
          )
          .get();
      if (targetCount < 1 || rows.length >= targetCount)
        throw StateError(
          'This session already contains its full photo set. Restore it from the Gallery review queue instead.',
        );
      final restoredSequences = <int>{};
      for (var index = 0; index < rows.length; index++) {
        final sequence = rows[index].read<int>('sequence_index');
        if (sequence < 0 ||
            sequence >= targetCount ||
            sequence != index ||
            !restoredSequences.add(sequence)) {
          throw StateError(
            'The saved photo sequence is inconsistent. The session cannot be resumed safely.',
          );
        }
      }
      final retakeRows = await db
          .customSelect(
            'SELECT COUNT(*) AS retake_count FROM captures WHERE session_id = ? AND event_id = ? AND is_retaken = 1',
            variables: [
              Variable.withString(requestedId),
              Variable.withString(event.id),
            ],
          )
          .getSingle();
      final restoredRetakeCount = retakeRows.read<int>('retake_count');
      final storage = ref.read(mediaStorageServiceProvider);
      final restoredPhotos = <StoredMediaFile>[];
      final restoredIds = <String>[];
      final restoredRecipes = <EditRecipe>[];
      for (final row in rows) {
        final relativePath = row.read<String>('original_path');
        final file = await storage.resolveScopedFile(
          eventId: event.id,
          relativePath: relativePath,
        );
        if (!await file.exists())
          throw StateError(
            'A required original photo is missing: $relativePath',
          );
        restoredPhotos.add(
          StoredMediaFile(
            relativePath: relativePath,
            absolutePath: file.path,
            byteSize: row.read<int>('byte_size'),
            sha256Checksum: row.readNullable<String>('checksum_sha256') ?? '',
          ),
        );
        restoredIds.add(row.read<String>('id'));
        restoredRecipes.add(
          _decodeEditRecipe(row.readNullable<String>('edit_recipe_json')),
        );
      }
      final composition = session.readNullable<String>(
        'final_composition_path',
      );
      String? compositionAbsolute;
      if (composition != null && composition.isNotEmpty) {
        final file = await storage.resolveScopedFile(
          eventId: event.id,
          relativePath: composition,
        );
        if (await file.exists()) compositionAbsolute = file.path;
      }
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final transitioned = await db.customUpdate(
        'UPDATE sessions SET state = ?, completed_at = NULL, approved_for_slideshow = 0, updated_at = ? WHERE id = ? AND event_id = ? AND state = ?',
        variables: [
          Variable.withString('capturing'),
          Variable.withInt(now),
          Variable.withString(requestedId),
          Variable.withString(event.id),
          Variable.withString('interrupted'),
        ],
        updates: {db.sessions},
      );
      if (transitioned != 1)
        throw StateError(
          'This session changed while it was being restored. Refresh the Gallery and try again.',
        );
      if (!mounted) return;
      setState(() {
        _sessionId = requestedId;
        _sessionPersisted = true;
        _sessionTemplate = template;
        _sessionTargetShotCount = targetCount;
        _photos.addAll(restoredPhotos);
        _captureIds.addAll(restoredIds);
        _guestPhotoRecipes.addAll(restoredRecipes);
        _retakesUsed = restoredRetakeCount;
        _selectedGuestPhotoIndex = restoredPhotos.isEmpty
            ? 0
            : restoredPhotos.length - 1;
        _compositionPath = compositionAbsolute;
        _compositionRelativePath = compositionAbsolute == null
            ? null
            : composition;
        _originalCompositionPath = compositionAbsolute;
        _restoringSession = false;
        _error = null;
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _restoringSession = false;
          _error = 'Could not resume session: $error';
        });
    }
  }

  Future<void> _connectCamera({
    CameraDeviceInfo? preferred,
    bool? enableAudioOverride,
  }) async {
    if (_connecting || _recording || _stoppingRecording || _capturing) return;
    if (_driver.isRecordingVideo) {
      if (mounted) {
        setState(() {
          _error = 'Cannot reconnect camera while a video recording is active.';
        });
      }
      return;
    }
    final event = ref.read(eventControllerProvider).activeEvent;
    final wantsAudio =
        enableAudioOverride ??
        (event != null && _isVideoMode(event) && !_audioPermissionDenied);
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final devices = await _driver.discoverCameras();
      if (devices.isEmpty) {
        throw StateError('No built-in camera is available on this device.');
      }
      final selected =
          preferred ??
          devices.firstWhere(
            (device) => device.category == CameraCategory.builtInRear,
            orElse: () => devices.first,
          );
      await _driver.connect(
        selected,
        qualityPreset: _selectedQualityPreset,
        enableAudio: wantsAudio,
        fallbackWithoutAudio: false,
      );
      final snap = _driver.currentSnapshot;
      if (!mounted) return;
      setState(() {
        _selectedCamera = snap.activeDevice ?? selected;
        _selectedQualityPreset = snap.qualityPreset;
        _audioEnabled = snap.isAudioEnabled;
        _audioPermissionDenied = snap.audioPermissionDenied;
        _cameraWarning = snap.warningMessage;
        _connecting = false;
      });
    } on CameraPermissionDeniedException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _audioPermissionDenied = error.isAudio;
        _audioEnabled = false;
        _connecting = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _connecting = false;
      });
    }
  }

  Future<void> _switchCamera() async {
    final devices = _driver.discoveredDevices;
    if (devices.length < 2 || _isBusy || _driver.isRecordingVideo) return;
    final currentIndex = devices.indexWhere((d) => d.id == _selectedCamera?.id);
    final next = devices[(currentIndex + 1) % devices.length];
    await _connectCamera(preferred: next);
  }

  Future<TemplateDefinition> _resolveTemplate(StudioEvent event) async {
    final repository = ref.read(templateRepositoryProvider);
    final items = await repository.listForEvent(event.id);
    final activeId = await repository.activeTemplateId(event.id);
    for (final item in items) {
      if (item.id == activeId &&
          item.eventId == event.id &&
          item.printFormat == event.settings.printFormat &&
          item.photoSlots.length == event.settings.photosPerSession) {
        return item;
      }
    }
    final eventBuiltin = TemplateCatalog.forEvent(
      eventId: event.id,
      format: event.settings.printFormat,
      photoCount: event.settings.photosPerSession,
    );
    // Reuse an already-saved event-scoped built-in copy (including any overlays
    // added by the operator) instead of overwriting it.
    for (final item in items) {
      if (item.id == eventBuiltin.id && item.eventId == event.id) {
        await repository.setActive(event.id, item.id);
        return item;
      }
    }
    await repository.saveForEvent(event.id, eventBuiltin);
    await repository.setActive(event.id, eventBuiltin.id);
    return eventBuiltin;
  }

  Future<void> _ensureSession(
    StudioEvent event, {
    String sessionType = 'photo',
  }) async {
    if (_sessionPersisted) return;
    final isVideo = sessionType == 'video';
    if (!isVideo) {
      _sessionTemplate ??= await _resolveTemplate(event);
    }
    final sessionId = _sessionId;
    final template = isVideo ? null : _sessionTemplate;
    if (sessionId == null ||
        (!isVideo && (template == null || template.eventId != event.id))) {
      throw StateError(
        'A valid event-owned session template is required before capture.',
      );
    }
    await ref
        .read(sessionLifecycleManagerProvider)
        .createSession(
          event: event,
          template: template,
          sessionType: sessionType,
          sessionIdOverride: sessionId,
        );
    _sessionPersisted = true;
  }

  Future<void> _composeSession(StudioEvent event) async {
    final template = _sessionTemplate;
    final sessionId = _sessionId;
    if (template == null ||
        sessionId == null ||
        _photos.length !=
            (_sessionTargetShotCount ?? template.photoSlots.length))
      return;
    if (mounted) setState(() => _composing = true);
    final tempPath = p.join(
      Directory.systemTemp.path,
      'ibs_composition_${_uuid.v4()}.jpg',
    );
    try {
      final storage = ref.read(mediaStorageServiceProvider);
      final backgroundPath = await resolveTemplateBackgroundPath(
        storage: storage,
        eventId: event.id,
        template: template,
      );
      final overlayPaths = await resolveTemplateOverlayPaths(
        storage: storage,
        eventId: event.id,
        template: template,
      );
      final result = await ref
          .read(templateCompositionServiceProvider)
          .compose(
            template: template,
            photoPaths: _photos.map((photo) => photo.absolutePath).toList(),
            outputPath: tempPath,
            backgroundPath: backgroundPath,
            overlayAssetPaths: overlayPaths,
          );
      final bytes = await File(result.outputPath).readAsBytes();
      final stored = await ref
          .read(mediaStorageServiceProvider)
          .writeSessionMediaAtomically(
            eventId: event.id,
            sessionId: sessionId,
            folder: SessionMediaFolder.finalOutput,
            fileName: 'composition_$sessionId.jpg',
            bytes: bytes,
          );
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final db = ref.read(studioDatabaseProvider);
      final updated = await db.customUpdate(
        'UPDATE sessions SET final_composition_path = ?, state = ?, completed_at = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state = ?',
        variables: [
          Variable.withString(stored.relativePath),
          Variable.withString('reviewing'),
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(sessionId),
          Variable.withString(event.id),
          Variable.withString('capturing'),
        ],
        updates: {db.sessions},
      );
      if (updated != 1)
        throw StateError(
          'The session changed before its composition could be saved.',
        );
      if (mounted)
        setState(() {
          _compositionPath = stored.absolutePath;
          _compositionRelativePath = stored.relativePath;
          _originalCompositionPath = stored.absolutePath;
        });
    } finally {
      final file = File(tempPath);
      if (await file.exists()) await file.delete();
      if (mounted) setState(() => _composing = false);
    }
  }

  Future<void> _finishSession() async {
    if (_isBusy) return;
    if (_sessionPersisted && _sessionId != null) {
      final eventId = ref.read(eventControllerProvider).activeEvent?.id;
      if (eventId == null) throw StateError('The active event is unavailable.');
      await ref
          .read(sessionLifecycleManagerProvider)
          .markCompleted(eventId: eventId, sessionId: _sessionId!);
    }
    if (!mounted) return;
    _completionTimer?.cancel();
    setState(() => _showCompletion = true);
    _completionTimer = Timer(const Duration(seconds: 30), _returnToWelcome);
  }

  void _returnToWelcome() {
    if (!mounted) return;
    _cancelCountdown();
    _completionTimer?.cancel();
    context.go(AppRoutes.welcome);
  }

  Future<void> _leaveCaptureSafely() async {
    if (_isBusy) return;
    final event = ref.read(eventControllerProvider).activeEvent;
    final isVideo = event != null && _isVideoMode(event);
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isVideo ? 'Leave this video session?' : 'Leave this photo session?',
        ),
        content: Text(
          isVideo
              ? 'If a session started, it will be marked for recovery before returning home.'
              : 'Your captured originals will be kept. This session will be marked for recovery so the booth attendant can continue it later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Stay here'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Leave session'),
          ),
        ],
      ),
    );
    if (leave != true) return;
    _cancelCountdown();
    if (_sessionPersisted && _sessionId != null && !_showCompletion) {
      final eventId = event?.id;
      if (eventId == null) throw StateError('The active event is unavailable.');
      await ref
          .read(sessionLifecycleManagerProvider)
          .markInterrupted(eventId: eventId, sessionId: _sessionId!);
    }
    if (mounted) context.go(AppRoutes.welcome);
  }

  Widget _buildInterruptedVideoReview(
    StudioEvent event,
    VideoRecoveryRecord record,
  ) {
    final canApprove = record.canApprove;
    final sizeLabel = record.hasSavedClip
        ? '${(record.byteSize / (1024 * 1024)).toStringAsFixed(2)} MB'
        : 'No clip persisted';
    final dimsLabel = record.widthPx > 0 && record.heightPx > 0
        ? '${record.widthPx}×${record.heightPx} (preview dimensions recorded)'
        : 'Dimensions unavailable';
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  canApprove
                      ? Icons.video_file_outlined
                      : Icons.error_outline_rounded,
                  color: canApprove
                      ? const Color(0xFFE0B45A)
                      : Colors.redAccent.shade100,
                  size: 64,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  canApprove
                      ? 'Interrupted Video — Clip Preserved'
                      : 'Interrupted Video — Clip Unavailable',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  canApprove
                      ? 'This video recording was interrupted, and the saved clip passed byte-size and checksum verification inside this event workspace. In-app video playback is scheduled for Batch 2.'
                      : (record.mediaIssue ??
                            'No recoverable video clip was saved for this session.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 15),
                ),
                const SizedBox(height: AppSpacing.lg),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Session: ${record.sessionId}',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Status: ${record.outcome.label}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'File size: $sizeLabel',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        'Resolution: $dimsLabel',
                        style: const TextStyle(color: Colors.white70),
                      ),
                      if (record.clipRelativePath != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        SelectableText(
                          'Path: ${record.clipRelativePath}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    _error!,
                    style: TextStyle(color: Colors.redAccent.shade100),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (canApprove)
                      FilledButton.icon(
                        onPressed: () async {
                          try {
                            await ref
                                .read(sessionLifecycleManagerProvider)
                                .markVideoSessionReviewed(
                                  eventId: event.id,
                                  sessionId: record.sessionId,
                                );
                            if (mounted) {
                              context.go(AppRoutes.operatorDashboard);
                            }
                          } catch (error) {
                            if (mounted) {
                              setState(() => _error = error.toString());
                            }
                          }
                        },
                        icon: const Icon(Icons.check_circle_outline),
                        label: const Text('Approve & Mark Complete'),
                      ),
                    if (canApprove && event.settings.qrSharingEnabled)
                      OutlinedButton.icon(
                        onPressed: _sharing
                            ? null
                            : () async {
                                setState(() => _sharing = true);
                                try {
                                  final url = await ref
                                      .read(localShareServerProvider)
                                      .createShare(
                                        eventId: event.id,
                                        sessionId: record.sessionId,
                                        relativeFilePath:
                                            record.clipRelativePath!,
                                        lifetime: Duration(
                                          minutes: event
                                              .settings
                                              .qrExpiryMinutes
                                              .clamp(1, 1440),
                                        ),
                                      );
                                  if (!mounted) return;
                                  await showDialog<void>(
                                    context: context,
                                    builder: (dialogContext) => AlertDialog(
                                      title: const Text('Scan to Get Video'),
                                      content: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          QrImageView(data: url, size: 220),
                                          const SizedBox(height: AppSpacing.sm),
                                          SelectableText(
                                            url,
                                            textAlign: TextAlign.center,
                                          ),
                                        ],
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(dialogContext).pop(),
                                          child: const Text('Close'),
                                        ),
                                      ],
                                    ),
                                  );
                                } catch (error) {
                                  if (mounted) {
                                    setState(() => _error = error.toString());
                                  }
                                } finally {
                                  if (mounted) setState(() => _sharing = false);
                                }
                              },
                        icon: const Icon(Icons.qr_code_2),
                        label: const Text('Share Video QR'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          await ref
                              .read(sessionLifecycleManagerProvider)
                              .archiveInterruptedSession(
                                eventId: event.id,
                                sessionId: record.sessionId,
                              );
                          if (mounted) {
                            context.go(AppRoutes.operatorDashboard);
                          }
                        } catch (error) {
                          if (mounted) {
                            setState(() => _error = error.toString());
                          }
                        }
                      },
                      icon: const Icon(Icons.archive_outlined),
                      label: const Text('Archive Record'),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go(AppRoutes.operatorDashboard),
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Back to Dashboard'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompletion(StudioEvent event) {
    final isVideo =
        _savedVideo != null &&
        _videoOutcome != VideoRecordingOutcome.unrecoverableFailed;
    final isInterruptedSaved =
        _videoOutcome == VideoRecordingOutcome.interruptedSaved;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isInterruptedSaved
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_rounded,
                  color: isInterruptedSaved
                      ? const Color(0xFFE0B45A)
                      : const Color(0xFF83B78C),
                  size: 76,
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  isInterruptedSaved ? 'Clip Saved for Recovery' : 'Thank you!',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  isVideo
                      ? (isInterruptedSaved
                            ? 'Recording was interrupted and the partial video clip was verified and saved under this event.'
                            : 'Your video clip has been finalised and saved offline inside this event workspace.')
                      : 'Your photo experience is complete. Your photos have been saved.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 16),
                ),
                if (isVideo) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    '${(_savedVideo!.byteSize / (1024 * 1024)).toStringAsFixed(2)} MB • ${_audioEnabled ? 'Audio recorded' : 'No audio'}',
                    style: const TextStyle(color: Colors.white54, fontSize: 13),
                  ),
                ],
                if (_compositionPath != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Image.file(
                        File(_compositionPath!),
                        fit: BoxFit.contain,
                        width: double.infinity,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.xl),
                FilledButton.icon(
                  onPressed: _resetForNextSession,
                  icon: const Icon(Icons.home_outlined),
                  label: const Text('Ready for the Next Guest'),
                ),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'The kiosk will return automatically in 30 seconds.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _resetForNextSession() {
    _cancelCountdown();
    _completionTimer?.cancel();
    setState(() {
      _showCompletion = false;
      _clearSessionState();
    });
    context.go(AppRoutes.welcome);
  }

  Future<void> _startVideoRecording(StudioEvent event) async {
    if (_isBusy || _selectedCamera == null || _driver.isRecordingVideo) return;
    if (!_driver.capabilities.supportsVideo) {
      setState(() {
        _error = 'Video recording is not supported or verified on this camera.';
      });
      return;
    }
    setState(() {
      _error = null;
      _savedVideo = null;
      _videoOutcome = null;
      _videoDiagnosticDetail = null;
      _recordingElapsedSeconds = 0;
      _sequencePrompt = 'Get ready to record your video!';
    });

    final completedCountdown = await _runCountdown(
      event.settings.countdownSeconds,
    );
    if (!completedCountdown || !mounted) {
      if (mounted) {
        setState(() => _sequencePrompt = 'Countdown cancelled.');
      }
      return;
    }

    final maxSeconds = event.settings.videoDurationSeconds.clamp(3, 180);
    try {
      _sessionId ??= _uuid.v4();
      await _ensureSession(event, sessionType: 'video');
      await _driver.startVideoRecording();
      if (!mounted) {
        await _stopVideoRecording(event, interrupted: true);
        return;
      }
      setState(() {
        _recording = true;
        _recordingElapsedSeconds = 0;
        _sequencePrompt = _audioEnabled
            ? 'Recording video with audio…'
            : 'Recording video (no audio)…';
      });
      _recordingTickTimer?.cancel();
      _recordingTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_recording) return;
        setState(() => _recordingElapsedSeconds++);
      });
      _maxRecordingTimer?.cancel();
      _maxRecordingTimer = Timer(Duration(seconds: maxSeconds), () {
        if (mounted && _recording && !_stoppingRecording) {
          unawaited(_stopVideoRecording(event, interrupted: false));
        }
      });
    } catch (error) {
      if (_sessionPersisted && _sessionId != null) {
        try {
          await ref
              .read(sessionLifecycleManagerProvider)
              .markInterrupted(eventId: event.id, sessionId: _sessionId!);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _recording = false;
          _error = error.toString().replaceFirst('Exception: ', '');
          _sequencePrompt = 'Could not start video recording.';
        });
      }
    }
  }

  Future<VideoRecordingOutcome> _stopVideoRecording(
    StudioEvent event, {
    required bool interrupted,
    MobileCameraDriver? capturedDriver,
    SessionLifecycleManager? capturedLifecycle,
    StudioLogger? capturedLogger,
    String? capturedSessionId,
    bool? capturedSessionPersisted,
  }) async {
    final driver = capturedDriver ?? _driver;
    final lifecycle =
        capturedLifecycle ?? ref.read(sessionLifecycleManagerProvider);
    final logger = capturedLogger ?? ref.read(studioLoggerProvider);
    final sessionId = capturedSessionId ?? _sessionId;
    final sessionPersisted = capturedSessionPersisted ?? _sessionPersisted;

    if ((!_recording && !driver.isRecordingVideo) || _stoppingRecording) {
      return _videoOutcome ?? VideoRecordingOutcome.unrecoverableFailed;
    }
    _recordingTickTimer?.cancel();
    _recordingTickTimer = null;
    _maxRecordingTimer?.cancel();
    _maxRecordingTimer = null;
    if (mounted && !_isDisposed) {
      setState(() {
        _stoppingRecording = true;
        _sequencePrompt = 'Finalizing video clip…';
      });
    } else {
      _stoppingRecording = true;
    }

    final tempPath = p.join(
      Directory.systemTemp.path,
      'ibs_video_${_uuid.v4()}.mp4',
    );
    try {
      if (sessionId == null) {
        throw StateError('Missing session ID for active video recording.');
      }
      await driver.stopVideoRecording(outputPath: tempPath);
      final file = File(tempPath);
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw const MediaStorageException('Recorded video file is empty.');
      }
      final snap = driver.currentSnapshot;
      final saved = await lifecycle.recordVideoCapture(
        eventId: event.id,
        sessionId: sessionId,
        bytes: bytes,
        finalSessionState: interrupted ? 'interrupted' : 'completed',
        widthPx: snap.previewWidthPx ?? 0,
        heightPx: snap.previewHeightPx ?? 0,
      );
      final outcome = interrupted
          ? VideoRecordingOutcome.interruptedSaved
          : VideoRecordingOutcome.finalized;
      _recording = false;
      _stoppingRecording = false;
      _savedVideo = saved.media;
      _videoOutcome = outcome;
      _videoDiagnosticDetail = null;
      if (mounted && !_isDisposed) {
        setState(() {
          _showCompletion = true;
          _sequencePrompt = interrupted
              ? 'Recording interrupted; clip saved for recovery.'
              : 'Video saved!';
        });
        _completionTimer?.cancel();
        _completionTimer = Timer(const Duration(seconds: 30), _returnToWelcome);
      }
      return outcome;
    } catch (error) {
      final diagnostic = error.toString();
      logger.error(
        'Capture',
        'Video recording failed and clip was NOT saved (session: $sessionId): $diagnostic',
        error,
      );
      if (sessionPersisted && sessionId != null) {
        try {
          await lifecycle.markInterrupted(
            eventId: event.id,
            sessionId: sessionId,
          );
        } catch (_) {}
      }
      _recording = false;
      _stoppingRecording = false;
      _savedVideo = null;
      _videoOutcome = VideoRecordingOutcome.unrecoverableFailed;
      _videoDiagnosticDetail = diagnostic;
      if (mounted && !_isDisposed) {
        setState(() {
          _showCompletion = false;
          _error =
              'Video clip was NOT saved. Session marked interrupted for operator review. Diagnostic: $_videoDiagnosticDetail';
          _sequencePrompt = 'Recording failed — clip not saved.';
        });
      }
      return VideoRecordingOutcome.unrecoverableFailed;
    } finally {
      final temp = File(tempPath);
      if (await temp.exists()) {
        try {
          await temp.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _startAutoSequence() async {
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null ||
        _isVideoMode(event) ||
        _isBusy ||
        _selectedCamera == null) {
      return;
    }
    final targetCount =
        _sessionTargetShotCount ?? event.settings.photosPerSession;
    if (_photos.length >= targetCount) return;

    setState(() {
      _autoSequenceActive = true;
      _error = null;
      _countdownCancelled = false;
    });
    try {
      while (mounted && !_countdownCancelled && _photos.length < targetCount) {
        final shotNumber = _photos.length + 1;
        setState(() {
          _sequencePrompt = 'Get ready for photo $shotNumber of $targetCount!';
        });
        await _capture(partOfSequence: true);
        if (!mounted || _countdownCancelled || _error != null) break;
        if (_photos.length < targetCount) {
          final delaySeconds = event.settings.interShotDelaySeconds.clamp(
            1,
            10,
          );
          setState(() {
            _sequencePrompt = 'Great shot! Next pose coming up…';
          });
          final keptGoing = await _delayCancellable(
            Duration(seconds: delaySeconds),
          );
          if (!keptGoing) break;
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _autoSequenceActive = false;
          _sequencePrompt = _photos.length >= targetCount
              ? 'Your photo set is ready!'
              : _countdownCancelled
              ? 'Sequence paused.'
              : 'Look at the camera and get ready to pose';
        });
      }
    }
  }

  Future<void> _capture({
    bool isRetake = false,
    bool partOfSequence = false,
  }) async {
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null ||
        _isVideoMode(event) ||
        _capturing ||
        _recording ||
        _stoppingRecording ||
        _connecting ||
        _driver.isRecordingVideo ||
        _selectedCamera == null) {
      return;
    }
    final targetCount =
        _sessionTargetShotCount ?? event.settings.photosPerSession;
    if (!isRetake && _photos.length >= targetCount) return;
    if (isRetake &&
        (!event.settings.allowRetakes ||
            _retakesUsed >= event.settings.maxRetakes ||
            _photos.isEmpty)) {
      return;
    }

    setState(() {
      _capturing = true;
      _error = null;
      if (isRetake) {
        _compositionPath = null;
        _compositionRelativePath = null;
        _originalCompositionPath = null;
        _showBefore = false;
      }
    });
    try {
      final completedCountdown = await _runCountdown(
        event.settings.countdownSeconds,
      );
      if (!completedCountdown || !mounted) return;
      setState(() {
        _countdown = 0;
        _showFlash = true;
      });
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 180), () {
          if (mounted) setState(() => _showFlash = false);
        }),
      );

      _sessionId ??= _uuid.v4();
      await _ensureSession(event, sessionType: 'photo');
      final tempPath = p.join(
        Directory.systemTemp.path,
        'ibs_${_uuid.v4()}.jpg',
      );
      try {
        await _driver.capturePhoto(outputPath: tempPath);
        final bytes = await File(tempPath).readAsBytes();
        final sequence = isRetake ? _photos.length - 1 : _photos.length;
        final previewSize = _driver.previewController?.value.previewSize;
        final oldId = isRetake ? _captureIds.last : null;
        final recorded = await ref
            .read(sessionLifecycleManagerProvider)
            .recordPhotoCapture(
              eventId: event.id,
              sessionId: _sessionId!,
              sequenceIndex: sequence,
              bytes: bytes,
              widthPx: previewSize?.width.round() ?? 0,
              heightPx: previewSize?.height.round() ?? 0,
              replacingCaptureId: oldId,
            );
        if (!mounted) return;
        if (isRetake) {
          _captureIds.removeLast();
          _photos.removeLast();
          if (_guestPhotoRecipes.isNotEmpty) _guestPhotoRecipes.removeLast();
          _retakesUsed++;
        }
        setState(() {
          _photos.add(recorded.media);
          _captureIds.add(recorded.captureId);
          _guestPhotoRecipes.add(const EditRecipe());
          _selectedGuestPhotoIndex = _photos.length - 1;
          _selectedGuestFilter = 'none';
          _guestBrightness = 0;
          _guestContrast = 1;
          _guestSaturation = 1;
          _guestWarmth = 0;
        });
        if (_photos.length >= targetCount) {
          await _composeSession(event);
        }
      } finally {
        final temp = File(tempPath);
        if (await temp.exists()) await temp.delete();
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) {
        setState(() {
          _countdown = 0;
          _capturing = false;
        });
      }
    }
  }

  void _clearSessionState() {
    _cancelCountdown();
    _recordingTickTimer?.cancel();
    _maxRecordingTimer?.cancel();
    _photos.clear();
    _captureIds.clear();
    _sessionId = null;
    _sessionTargetShotCount = null;
    _sessionPersisted = false;
    _sessionTemplate = null;
    _compositionPath = null;
    _compositionRelativePath = null;
    _originalCompositionPath = null;
    _savedVideo = null;
    _videoOutcome = null;
    _videoDiagnosticDetail = null;
    _recoveredVideoSession = null;
    _recording = false;
    _stoppingRecording = false;
    _recordingElapsedSeconds = 0;
    _guestPhotoRecipes.clear();
    _selectedGuestPhotoIndex = 0;
    _showBefore = false;
    _selectedGuestFilter = 'none';
    _guestBrightness = 0;
    _guestContrast = 1;
    _guestSaturation = 1;
    _guestWarmth = 0;
    _retakesUsed = 0;
    _error = null;
  }

  Widget _buildGuestAdjustment(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
    VoidCallback onChangeEnd,
  ) {
    final display = value.toStringAsFixed(2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70)),
            Text(
              display,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          onChanged: _filtering ? null : onChanged,
          onChangeEnd: (_) => onChangeEnd(),
        ),
      ],
    );
  }

  EditRecipe _currentGuestRecipe() => EditRecipe(
    filterId: _selectedGuestFilter,
    brightness: _guestBrightness,
    contrast: _guestContrast,
    saturation: _guestSaturation,
    warmth: _guestWarmth,
  );

  EditRecipe _decodeEditRecipe(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const EditRecipe();
    try {
      final value = jsonDecode(encoded);
      if (value is! Map) return const EditRecipe();
      return EditRecipe(
        brightness: (value['brightness'] as num?)?.toDouble() ?? 0,
        contrast: (value['contrast'] as num?)?.toDouble() ?? 1,
        saturation: (value['saturation'] as num?)?.toDouble() ?? 1,
        warmth: (value['warmth'] as num?)?.toDouble() ?? 0,
        skinSmoothing: (value['skinSmoothing'] as num?)?.toDouble() ?? 0,
        filterId: value['filterId'] as String? ?? 'none',
        rotationDegrees: value['rotationDegrees'] as int? ?? 0,
        mirrorHorizontal: value['mirrorHorizontal'] as bool? ?? false,
      );
    } catch (_) {
      return const EditRecipe();
    }
  }

  Future<void> _persistGuestRecipes(StudioEvent event) async {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    await ref
        .read(sessionLifecycleManagerProvider)
        .persistRecipes(
          eventId: event.id,
          sessionId: sessionId,
          captureIds: _captureIds,
          recipes: _guestPhotoRecipes,
        );
  }

  void _loadGuestRecipe(int index) {
    if (index < 0 || index >= _guestPhotoRecipes.length) return;
    final recipe = _guestPhotoRecipes[index];
    setState(() {
      _selectedGuestPhotoIndex = index;
      _selectedGuestFilter = recipe.filterId;
      _guestBrightness = recipe.brightness;
      _guestContrast = recipe.contrast;
      _guestSaturation = recipe.saturation;
      _guestWarmth = recipe.warmth;
      _showBefore = false;
    });
  }

  Widget _buildGuestReview(StudioEvent event) {
    final settings = event.settings;
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 48),
                const SizedBox(height: AppSpacing.sm),
                const Text(
                  'Your photos are ready!',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (_compositionPath != null) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Print preview',
                        style: TextStyle(
                          color: Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextButton.icon(
                        onPressed:
                            _filtering || _originalCompositionPath == null
                            ? null
                            : () => setState(() => _showBefore = !_showBefore),
                        icon: Icon(
                          _showBefore ? Icons.visibility : Icons.compare,
                        ),
                        label: Text(
                          _showBefore ? 'Show edited' : 'Before / after',
                        ),
                      ),
                    ],
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Image.file(
                        File(
                          _showBefore
                              ? _originalCompositionPath!
                              : _compositionPath!,
                        ),
                        key: ValueKey(
                          _showBefore
                              ? _originalCompositionPath
                              : _compositionPath,
                        ),
                        fit: BoxFit.contain,
                        width: double.infinity,
                      ),
                    ),
                  ),
                  if (_showBefore)
                    const Padding(
                      padding: EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        'Original composition',
                        style: TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ),
                ],
                const SizedBox(height: AppSpacing.lg),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Edit photo ${_selectedGuestPhotoIndex + 1} of ${_photos.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Select a frame below. Adjustments apply only to that photo.',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  height: 94,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _photos.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: AppSpacing.sm),
                    itemBuilder: (context, index) => InkWell(
                      onTap: _filtering ? null : () => _loadGuestRecipe(index),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: index == _selectedGuestPhotoIndex
                                ? Colors.white
                                : Colors.transparent,
                            width: 2,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Image.file(
                                File(_photos[index].absolutePath),
                                width: 78,
                                height: 84,
                                fit: BoxFit.cover,
                              ),
                              Positioned(
                                left: 4,
                                bottom: 3,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Choose your look',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (_filtering) const LinearProgressIndicator(),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final option in const [
                      ('none', 'Original'),
                      ('vivid', 'Vivid'),
                      ('warm', 'Warm'),
                      ('cool', 'Cool'),
                      ('mono', 'B&W'),
                      ('sepia', 'Vintage'),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: _selectedGuestFilter == option.$1,
                        onSelected: _filtering
                            ? null
                            : (_) => _applyGuestFilter(event, option.$1),
                      ),
                  ],
                ),
                if (_filtering)
                  const Padding(
                    padding: EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      'Updating your print preview...',
                      style: TextStyle(color: Colors.white70),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                _buildGuestAdjustment(
                  'Brightness',
                  _guestBrightness,
                  -0.5,
                  0.5,
                  (value) => setState(() => _guestBrightness = value),
                  () => _renderGuestEdits(event),
                ),
                _buildGuestAdjustment(
                  'Contrast',
                  _guestContrast,
                  0.5,
                  1.8,
                  (value) => setState(() => _guestContrast = value),
                  () => _renderGuestEdits(event),
                ),
                _buildGuestAdjustment(
                  'Saturation',
                  _guestSaturation,
                  0,
                  2,
                  (value) => setState(() => _guestSaturation = value),
                  () => _renderGuestEdits(event),
                ),
                _buildGuestAdjustment(
                  'Warmth',
                  _guestWarmth,
                  -1,
                  1,
                  (value) => setState(() => _guestWarmth = value),
                  () => _renderGuestEdits(event),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _filtering
                        ? null
                        : () {
                            setState(() {
                              _guestBrightness = 0;
                              _guestContrast = 1;
                              _guestSaturation = 1;
                              _guestWarmth = 0;
                              _selectedGuestFilter = 'none';
                              _showBefore = false;
                            });
                            if (_selectedGuestPhotoIndex <
                                _guestPhotoRecipes.length)
                              _guestPhotoRecipes[_selectedGuestPhotoIndex] =
                                  const EditRecipe();
                            _renderGuestEdits(event);
                          },
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Reset this photo'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const SizedBox(height: AppSpacing.lg),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (settings.allowRetakes &&
                        _retakesUsed < settings.maxRetakes)
                      OutlinedButton.icon(
                        onPressed: _capturing || _printing || _sharing
                            ? null
                            : () => _capture(isRetake: true),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Retake Last Photo'),
                      ),
                    if (settings.qrSharingEnabled)
                      FilledButton.icon(
                        onPressed: _sharing || _filtering || _capturing
                            ? null
                            : () => _shareGuestPhoto(event),
                        icon: const Icon(Icons.qr_code_2),
                        label: Text(
                          _sharing ? 'Preparing QR...' : 'Get Photo QR',
                        ),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: _printing || _filtering || _capturing
                          ? null
                          : () => _printGuestPhoto(event),
                      icon: const Icon(Icons.print_outlined),
                      label: Text(
                        _printing ? 'Preparing Print...' : 'Print My Photos',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                OutlinedButton.icon(
                  onPressed: _capturing || _printing || _sharing || _filtering
                      ? null
                      : _finishSession,
                  icon: const Icon(Icons.done_all),
                  label: const Text('Done - Start New Session'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _applyGuestFilter(StudioEvent event, String filterId) async {
    if (_filtering || _selectedGuestPhotoIndex >= _guestPhotoRecipes.length)
      return;
    _selectedGuestFilter = filterId;
    _guestPhotoRecipes[_selectedGuestPhotoIndex] = _currentGuestRecipe();
    setState(() => _showBefore = false);
    await _renderGuestEdits(event);
  }

  Future<void> _renderGuestEdits(StudioEvent event) async {
    if (_filtering || _sessionId == null || _sessionTemplate == null) return;
    if (_guestPhotoRecipes.length != _photos.length) {
      _guestPhotoRecipes
        ..clear()
        ..addAll(List<EditRecipe>.filled(_photos.length, const EditRecipe()));
    }
    _guestPhotoRecipes[_selectedGuestPhotoIndex] = _currentGuestRecipe();
    setState(() {
      _filtering = true;
      _showBefore = false;
    });
    final temporaryFiles = <File>[];
    try {
      await _persistGuestRecipes(event);
      final processor = ref.read(imageProcessorProvider);
      final processedPaths = <String>[];
      for (var index = 0; index < _photos.length; index++) {
        final photo = _photos[index];
        final recipe = _guestPhotoRecipes[index];
        final isNeutral =
            recipe.filterId == 'none' &&
            recipe.brightness == 0 &&
            recipe.contrast == 1 &&
            recipe.saturation == 1 &&
            recipe.warmth == 0;
        if (isNeutral) {
          processedPaths.add(photo.absolutePath);
          continue;
        }
        final tempPath = p.join(
          Directory.systemTemp.path,
          'ibs_guest_edit_${_uuid.v4()}.jpg',
        );
        temporaryFiles.add(File(tempPath));
        processedPaths.add(
          await processor.applyRecipe(
            originalFilePath: photo.absolutePath,
            outputFilePath: tempPath,
            recipe: recipe,
          ),
        );
      }
      final tempComposition = p.join(
        Directory.systemTemp.path,
        'ibs_guest_composition_${_uuid.v4()}.jpg',
      );
      temporaryFiles.add(File(tempComposition));
      final storage = ref.read(mediaStorageServiceProvider);
      final backgroundPath = await resolveTemplateBackgroundPath(
        storage: storage,
        eventId: event.id,
        template: _sessionTemplate!,
      );
      final overlays = await resolveTemplateOverlayPaths(
        storage: storage,
        eventId: event.id,
        template: _sessionTemplate!,
      );
      final result = await ref
          .read(templateCompositionServiceProvider)
          .compose(
            template: _sessionTemplate!,
            photoPaths: processedPaths,
            outputPath: tempComposition,
            backgroundPath: backgroundPath,
            overlayAssetPaths: overlays,
          );
      final bytes = await File(result.outputPath).readAsBytes();
      final stored = await storage.writeSessionMediaAtomically(
        eventId: event.id,
        sessionId: _sessionId!,
        folder: SessionMediaFolder.finalOutput,
        fileName: 'composition_edit_${_uuid.v4()}.jpg',
        bytes: bytes,
      );
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final db = ref.read(studioDatabaseProvider);
      final updated = await db.customUpdate(
        'UPDATE sessions SET final_composition_path = ?, state = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state IN (?, ?)',
        variables: [
          Variable.withString(stored.relativePath),
          Variable.withString('reviewing'),
          Variable.withInt(now),
          Variable.withString(_sessionId!),
          Variable.withString(event.id),
          Variable.withString('reviewing'),
          Variable.withString('capturing'),
        ],
        updates: {db.sessions},
      );
      if (updated != 1)
        throw StateError(
          'The session changed before the edited preview could be saved.',
        );
      if (mounted)
        setState(() {
          _compositionPath = stored.absolutePath;
          _compositionRelativePath = stored.relativePath;
        });
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update photo preview: $error')),
        );
    } finally {
      for (final file in temporaryFiles) {
        if (await file.exists()) await file.delete();
      }
      if (mounted) setState(() => _filtering = false);
    }
  }

  Future<void> _shareGuestPhoto(StudioEvent event) async {
    if (_sharing ||
        _filtering ||
        !event.settings.qrSharingEnabled ||
        _sessionId == null ||
        _compositionRelativePath == null)
      return;
    setState(() => _sharing = true);
    try {
      final url = await ref
          .read(localShareServerProvider)
          .createShare(
            eventId: event.id,
            sessionId: _sessionId!,
            relativeFilePath: _compositionRelativePath!,
            lifetime: Duration(
              minutes: event.settings.qrExpiryMinutes.clamp(1, 1440),
            ),
          );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Scan to Get Your Photo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QrImageView(data: url, size: 220),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                'Connect your phone to the same Wi-Fi network as the photo booth.',
              ),
              SelectableText(url, textAlign: TextAlign.center),
              Text(
                'Link expires in ${event.settings.qrExpiryMinutes} minutes.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not prepare photo QR: $error')),
        );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _printGuestPhoto(StudioEvent event) async {
    if (_printing ||
        _filtering ||
        _sessionId == null ||
        _compositionRelativePath == null)
      return;
    setState(() => _printing = true);
    try {
      final queue = ref.read(printQueueManagerProvider);
      if (event.settings.printApprovalMode == PrintApprovalMode.guest) {
        if (!mounted) return;
        final approved = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirm Your Print'),
            content: Text(
              'Print ${event.settings.defaultPrintCopies} ${event.settings.defaultPrintCopies == 1 ? 'copy' : 'copies'} of your photo?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Not now'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Approve & Print'),
              ),
            ],
          ),
        );
        if (approved != true) return;
      }
      var job = await queue.enqueue(
        eventId: event.id,
        sessionId: _sessionId!,
        relativeFilePath: _compositionRelativePath!,
        format: event.settings.printFormat,
        copies: event.settings.defaultPrintCopies,
        approvalMode: event.settings.printApprovalMode,
      );
      if (job.status == PrintJobStatus.awaitingApproval) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Print request sent to the booth attendant for approval.',
              ),
            ),
          );
        }
        return;
      }
      if (job.status == PrintJobStatus.pending) {
        job = await queue.processJob(job.id, eventId: event.id) ?? job;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              job.status == PrintJobStatus.needsVerification
                  ? 'Print submitted. Please collect your photo from the attendant.'
                  : job.status == PrintJobStatus.failed
                  ? 'Print could not be submitted. Please ask the booth attendant.'
                  : 'Print request added to the booth queue.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not queue print: $error')),
        );
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final event = ref.watch(eventControllerProvider).activeEvent;
    final cameraController = _driver.previewController;
    final target =
        _sessionTargetShotCount ?? event?.settings.photosPerSession ?? 0;
    final ready = cameraController?.value.isInitialized == true;

    return Scaffold(
      backgroundColor: AppColors.charcoalInk,
      appBar: AppBar(
        backgroundColor: AppColors.charcoalInk,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: widget.isGuestMode ? 'Leave session' : 'Back',
          onPressed: _recording || _stoppingRecording
              ? null
              : (_showCompletion ? _returnToWelcome : _leaveCaptureSafely),
          icon: const Icon(Icons.home_outlined),
        ),
        title: Text(
          event == null
              ? 'Photo Capture'
              : (widget.isGuestMode
                    ? event.name
                    : (_isVideoMode(event)
                          ? 'Video • ${event.name}'
                          : (_sessionId == null
                                ? 'Capture • ${event.name}'
                                : 'Resume Session • ${event.name}'))),
        ),
        actions: [
          IconButton(
            tooltip: 'Switch built-in camera',
            onPressed: _isBusy || _driver.discoveredDevices.length < 2
                ? null
                : _switchCamera,
            icon: const Icon(Icons.cameraswitch_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: _restoringSession
            ? const Center(child: CircularProgressIndicator())
            : event == null
            ? const Center(
                child: Text(
                  'Select an active event before starting a capture session.',
                  style: TextStyle(color: Colors.white),
                ),
              )
            : _recoveredVideoSession != null
            ? _buildInterruptedVideoReview(event, _recoveredVideoSession!)
            : _showCompletion &&
                  _videoOutcome != VideoRecordingOutcome.unrecoverableFailed
            ? _buildCompletion(event)
            : _compositionPath != null && _photos.length >= target
            ? _buildGuestReview(event)
            : Column(
                children: [
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusLg,
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (ready)
                                CameraPreview(cameraController!)
                              else
                                ColoredBox(
                                  color: Colors.black,
                                  child: Center(
                                    child: _connecting
                                        ? const CircularProgressIndicator()
                                        : Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.no_photography_outlined,
                                                color: Colors.white54,
                                                size: 64,
                                              ),
                                              const SizedBox(
                                                height: AppSpacing.md,
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: _connecting
                                                    ? null
                                                    : () => _connectCamera(
                                                        preferred:
                                                            _selectedCamera,
                                                      ),
                                                icon: const Icon(Icons.refresh),
                                                label: const Text(
                                                  'Connect Camera',
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              if (_showFlash)
                                const ColoredBox(color: Colors.white),
                              if (_countdown > 0)
                                ColoredBox(
                                  color: Colors.black45,
                                  child: Center(
                                    child: Text(
                                      '$_countdown',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 112,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              if (_error != null)
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    color: Colors.red.shade900.withValues(
                                      alpha: .9,
                                    ),
                                    child: Text(
                                      _error!,
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      children: [
                        Text(
                          _sequencePrompt,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          alignment: WrapAlignment.center,
                          children: [
                            Chip(
                              label: Text(_selectedQualityPreset.label),
                              visualDensity: VisualDensity.compact,
                            ),
                            if (_isVideoMode(event))
                              Chip(
                                avatar: Icon(
                                  _audioEnabled ? Icons.mic : Icons.mic_off,
                                  size: 16,
                                ),
                                label: Text(
                                  _audioEnabled ? 'Audio on' : 'Audio off',
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                          ],
                        ),
                        if (_cameraWarning != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            _cameraWarning!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFE0B45A),
                              fontSize: 12,
                            ),
                          ),
                        ],
                        if (_audioPermissionDenied &&
                            _isVideoMode(event) &&
                            !ready) ...[
                          const SizedBox(height: AppSpacing.xs),
                          TextButton.icon(
                            onPressed: _connecting
                                ? null
                                : () => _connectCamera(
                                    preferred: _selectedCamera,
                                    enableAudioOverride: false,
                                  ),
                            icon: const Icon(Icons.mic_off),
                            label: const Text('Continue Without Audio'),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _isVideoMode(event)
                                  ? '${_recordingElapsedSeconds}s / ${event.settings.videoDurationSeconds.clamp(3, 180)}s'
                                  : '${_photos.length} / $target photos',
                              style: const TextStyle(color: Colors.white),
                            ),
                            Text(
                              _selectedCamera?.displayName ??
                                  'Camera not connected',
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        LinearProgressIndicator(
                          value: _isVideoMode(event)
                              ? (_recordingElapsedSeconds /
                                        event.settings.videoDurationSeconds
                                            .clamp(3, 180))
                                    .clamp(0.0, 1.0)
                              : (target == 0 ? 0 : _photos.length / target),
                          minHeight: 5,
                        ),
                        if (_composing) ...[
                          const SizedBox(height: AppSpacing.sm),
                          const Text(
                            'Creating print-ready composition…',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        if (_isVideoMode(event))
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              if (!_driver.capabilities.supportsVideo && ready)
                                const Text(
                                  'Video recording is unavailable on this camera.',
                                  style: TextStyle(color: Color(0xFFE0B45A)),
                                ),
                              if (_countdown > 0)
                                OutlinedButton.icon(
                                  onPressed: _cancelCountdown,
                                  icon: const Icon(Icons.close),
                                  label: const Text('Cancel Countdown'),
                                ),
                              if (_recording)
                                FilledButton.icon(
                                  onPressed: _stoppingRecording
                                      ? null
                                      : () => _stopVideoRecording(
                                          event,
                                          interrupted: false,
                                        ),
                                  icon: const Icon(Icons.stop_circle_outlined),
                                  label: Text(
                                    _stoppingRecording
                                        ? 'Saving…'
                                        : 'Stop & Save Video',
                                  ),
                                )
                              else
                                FilledButton.icon(
                                  onPressed:
                                      !ready ||
                                          !_driver.capabilities.supportsVideo ||
                                          _isBusy ||
                                          _countdown > 0
                                      ? null
                                      : () => _startVideoRecording(event),
                                  icon: const Icon(Icons.videocam_outlined),
                                  label: Text(
                                    _stoppingRecording
                                        ? 'Finalizing…'
                                        : 'Start Video Recording',
                                  ),
                                ),
                            ],
                          )
                        else
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: AppSpacing.sm,
                            runSpacing: AppSpacing.sm,
                            children: [
                              if (_countdown > 0)
                                OutlinedButton.icon(
                                  onPressed: _cancelCountdown,
                                  icon: const Icon(Icons.close),
                                  label: const Text('Cancel Countdown'),
                                ),
                              if (_photos.isNotEmpty &&
                                  event.settings.allowRetakes &&
                                  _retakesUsed < event.settings.maxRetakes)
                                OutlinedButton.icon(
                                  onPressed:
                                      _capturing ||
                                          _autoSequenceActive ||
                                          _recording
                                      ? null
                                      : () => _capture(isRetake: true),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Retake Last'),
                                ),
                              if (_photos.length >= target)
                                OutlinedButton.icon(
                                  onPressed:
                                      _capturing ||
                                          _autoSequenceActive ||
                                          _recording
                                      ? null
                                      : _finishSession,
                                  icon: const Icon(Icons.check_circle_outline),
                                  label: const Text('Finish & New Session'),
                                ),
                              if (_photos.length < target)
                                FilledButton.icon(
                                  onPressed: !ready || _isBusy
                                      ? null
                                      : () => _startAutoSequence(),
                                  icon: const Icon(Icons.camera_alt),
                                  label: Text(
                                    _autoSequenceActive || _capturing
                                        ? 'Capturing…'
                                        : _photos.isEmpty
                                        ? 'Start $target-Photo Sequence'
                                        : 'Continue Sequence',
                                  ),
                                ),
                              if (!widget.isGuestMode &&
                                  _photos.length < target)
                                OutlinedButton.icon(
                                  onPressed: !ready || _isBusy
                                      ? null
                                      : () => _capture(),
                                  icon: const Icon(Icons.camera_outlined),
                                  label: const Text('Single Shot'),
                                ),
                            ],
                          ),
                        if (!_isVideoMode(event)) ...[
                          const SizedBox(height: AppSpacing.md),
                          SizedBox(
                            height: 76,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _photos.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: AppSpacing.xs),
                              itemBuilder: (context, index) => ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.file(
                                  File(_photos[index].absolutePath),
                                  width: 76,
                                  height: 76,
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
