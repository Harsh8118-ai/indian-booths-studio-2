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
import '../../../core/storage/media_storage_service.dart';
import '../../../domain/camera/camera_driver.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _restoreRequestedSession();
      if (mounted) await _connectCamera();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _driver.disconnect();
    } else if (state == AppLifecycleState.resumed && _selectedCamera != null) {
      _connectCamera(preferred: _selectedCamera);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _completionTimer?.cancel();
    _driver.disconnect();
    super.dispose();
  }

  Future<void> _restoreRequestedSession() async {
    final requestedId = GoRouterState.of(context).uri.queryParameters['resumeSession'];
    if (requestedId == null || requestedId.isEmpty) return;
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null) {
      if (mounted) setState(() => _error = 'Select the event that owns this session before resuming it.');
      return;
    }
    if (mounted) setState(() { _restoringSession = true; _error = null; });
    try {
      final db = ref.read(studioDatabaseProvider);
      final sessionRows = await db.customSelect(
        'SELECT id, event_id, template_id, target_shot_count, state, final_composition_path FROM sessions WHERE id = ? AND event_id = ? AND state = ? LIMIT 1',
        variables: [Variable.withString(requestedId), Variable.withString(event.id), Variable.withString('interrupted')],
      ).get();
      if (sessionRows.isEmpty) throw StateError('This interrupted session is no longer available in the active event.');
      final session = sessionRows.single;
      final targetCount = session.read<int>('target_shot_count');
      final templateId = session.readNullable<String>('template_id');
      if (templateId == null) throw StateError('The original session template is missing. The session cannot be resumed safely.');
      final templates = await ref.read(templateRepositoryProvider).listForEvent(event.id);
      TemplateDefinition? template;
      for (final item in templates) {
        if (item.id == templateId && item.eventId == event.id) { template = item; break; }
      }
      if (template == null || template.photoSlots.length != targetCount) {
        throw StateError('The original event template is unavailable or no longer matches this session.');
      }
      final rows = await db.customSelect(
        'SELECT id, sequence_index, original_path, byte_size, checksum_sha256, edit_recipe_json FROM captures WHERE session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1 ORDER BY sequence_index ASC',
        variables: [Variable.withString(requestedId), Variable.withString(event.id), Variable.withString('photo')],
      ).get();
      if (targetCount < 1 || rows.length >= targetCount) throw StateError('This session already contains its full photo set. Restore it from the Gallery review queue instead.');
      final restoredSequences = <int>{};
      for (var index = 0; index < rows.length; index++) {
        final sequence = rows[index].read<int>('sequence_index');
        if (sequence < 0 || sequence >= targetCount || sequence != index || !restoredSequences.add(sequence)) {
          throw StateError('The saved photo sequence is inconsistent. The session cannot be resumed safely.');
        }
      }
      final retakeRows = await db.customSelect(
        'SELECT COUNT(*) AS retake_count FROM captures WHERE session_id = ? AND event_id = ? AND is_retaken = 1',
        variables: [Variable.withString(requestedId), Variable.withString(event.id)],
      ).getSingle();
      final restoredRetakeCount = retakeRows.read<int>('retake_count');
      final storage = ref.read(mediaStorageServiceProvider);
      final restoredPhotos = <StoredMediaFile>[];
      final restoredIds = <String>[];
      final restoredRecipes = <EditRecipe>[];
      for (final row in rows) {
        final relativePath = row.read<String>('original_path');
        final file = await storage.resolveScopedFile(eventId: event.id, relativePath: relativePath);
        if (!await file.exists()) throw StateError('A required original photo is missing: $relativePath');
        restoredPhotos.add(StoredMediaFile(
          relativePath: relativePath,
          absolutePath: file.path,
          byteSize: row.read<int>('byte_size'),
          sha256Checksum: row.readNullable<String>('checksum_sha256') ?? '',
        ));
        restoredIds.add(row.read<String>('id'));
        restoredRecipes.add(_decodeEditRecipe(row.readNullable<String>('edit_recipe_json')));
      }
      final composition = session.readNullable<String>('final_composition_path');
      String? compositionAbsolute;
      if (composition != null && composition.isNotEmpty) {
        final file = await storage.resolveScopedFile(eventId: event.id, relativePath: composition);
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
      if (transitioned != 1) throw StateError('This session changed while it was being restored. Refresh the Gallery and try again.');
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
        _selectedGuestPhotoIndex = restoredPhotos.isEmpty ? 0 : restoredPhotos.length - 1;
        _compositionPath = compositionAbsolute;
        _compositionRelativePath = compositionAbsolute == null ? null : composition;
        _originalCompositionPath = compositionAbsolute;
        _restoringSession = false;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() { _restoringSession = false; _error = 'Could not resume session: $error'; });
    }
  }

  Future<void> _connectCamera({CameraDeviceInfo? preferred}) async {
    if (_connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final devices = await _driver.discoverCameras();
      if (devices.isEmpty) {
        throw StateError('No built-in camera is available on this device.');
      }
      final selected = preferred ??
          devices.firstWhere(
            (device) => device.category == CameraCategory.builtInRear,
            orElse: () => devices.first,
          );
      await _driver.connect(selected);
      if (!mounted) return;
      setState(() {
        _selectedCamera = selected;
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
    if (devices.length < 2 || _connecting || _capturing) return;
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

  Future<void> _ensureSession(StudioEvent event) async {
    if (_sessionPersisted) return;
    _sessionTemplate ??= await _resolveTemplate(event);
    final sessionId = _sessionId;
    final template = _sessionTemplate;
    if (sessionId == null || template == null || template.eventId != event.id) {
      throw StateError('A valid event-owned session template is required before capture.');
    }
    final db = ref.read(studioDatabaseProvider);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await db.transaction(() async {
      await db.customStatement(
        'INSERT INTO sessions (id, event_id, template_id, session_type, target_shot_count, state, final_composition_path, preview_composition_path, approved_for_slideshow, started_at, completed_at, updated_at, recovered_from_crash) '
        'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 0, ?, NULL, ?, 0)',
        [
          sessionId,
          event.id,
          template.id,
          event.settings.experienceMode.name,
          event.settings.photosPerSession,
          'capturing',
          now,
          now,
        ],
      );
    });
    _sessionPersisted = true;
  }

  Future<void> _composeSession(StudioEvent event) async {
    final template = _sessionTemplate;
    final sessionId = _sessionId;
    if (template == null || sessionId == null || _photos.length != (_sessionTargetShotCount ?? template.photoSlots.length)) return;
    if (mounted) setState(() => _composing = true);
    final tempPath = p.join(Directory.systemTemp.path, 'ibs_composition_${_uuid.v4()}.jpg');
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
      final result = await ref.read(templateCompositionServiceProvider).compose(
        template: template,
        photoPaths: _photos.map((photo) => photo.absolutePath).toList(),
        outputPath: tempPath,
        backgroundPath: backgroundPath,
        overlayAssetPaths: overlayPaths,
      );
      final bytes = await File(result.outputPath).readAsBytes();
      final stored = await ref.read(mediaStorageServiceProvider).writeSessionMediaAtomically(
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
      if (updated != 1) throw StateError('The session changed before its composition could be saved.');
      if (mounted) setState(() { _compositionPath = stored.absolutePath; _compositionRelativePath = stored.relativePath; _originalCompositionPath = stored.absolutePath; });
    } finally {
      final file = File(tempPath);
      if (await file.exists()) await file.delete();
      if (mounted) setState(() => _composing = false);
    }
  }

  Future<void> _finishSession() async {
    if (_capturing || _composing || _filtering || _printing || _sharing) return;
    if (_sessionPersisted && _sessionId != null) {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final eventId = ref.read(eventControllerProvider).activeEvent?.id;
      if (eventId == null) throw StateError('The active event is unavailable.');
      final db = ref.read(studioDatabaseProvider);
      final updated = await db.customUpdate(
        'UPDATE sessions SET state = ?, completed_at = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state IN (?, ?)',
        variables: [
          Variable.withString('completed'),
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(_sessionId!),
          Variable.withString(eventId),
          Variable.withString('reviewing'),
          Variable.withString('completed'),
        ],
        updates: {db.sessions},
      );
      if (updated != 1) throw StateError('The session could not be completed because its state changed.');
    }
    if (!mounted) return;
    _completionTimer?.cancel();
    setState(() => _showCompletion = true);
    _completionTimer = Timer(const Duration(seconds: 30), _returnToWelcome);
  }

  void _returnToWelcome() {
    if (!mounted) return;
    _completionTimer?.cancel();
    context.go(AppRoutes.welcome);
  }

  Future<void> _leaveCaptureSafely() async {
    if (_capturing || _composing || _filtering || _printing || _sharing) return;
    final leave = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: const Text('Leave this photo session?'),
      content: const Text('Your captured originals will be kept. This session will be marked for recovery so the booth attendant can continue it later.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Stay here')),
        FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Leave session')),
      ],
    ));
    if (leave != true) return;
    if (_sessionPersisted && _sessionId != null) {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
      final eventId = ref.read(eventControllerProvider).activeEvent?.id;
      if (eventId == null) throw StateError('The active event is unavailable.');
      final db = ref.read(studioDatabaseProvider);
      final updated = await db.customUpdate(
        'UPDATE sessions SET state = ?, updated_at = ? WHERE id = ? AND event_id = ? AND state IN (?, ?)',
        variables: [
          Variable.withString('interrupted'),
          Variable.withInt(now),
          Variable.withString(_sessionId!),
          Variable.withString(eventId),
          Variable.withString('capturing'),
          Variable.withString('reviewing'),
        ],
        updates: {db.sessions},
      );
      if (updated != 1) throw StateError('The session state changed before it could be safely interrupted.');
    }
    if (mounted) context.go(AppRoutes.welcome);
  }

  Widget _buildCompletion(StudioEvent event) {
    return SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF83B78C), size: 76),
          const SizedBox(height: AppSpacing.md),
          const Text('Thank you!', style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w700)),
          const SizedBox(height: AppSpacing.sm),
          const Text('Your photo experience is complete. Your photos have been saved.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 16)),
          if (_compositionPath != null) ...[
            const SizedBox(height: AppSpacing.lg),
            ClipRRect(borderRadius: BorderRadius.circular(AppSpacing.radiusLg), child: Container(color: Colors.white, padding: const EdgeInsets.all(AppSpacing.sm), child: Image.file(File(_compositionPath!), fit: BoxFit.contain, width: double.infinity))),
          ],
          const SizedBox(height: AppSpacing.xl),
          FilledButton.icon(onPressed: _resetForNextSession, icon: const Icon(Icons.home_outlined), label: const Text('Ready for the Next Guest')),
          const SizedBox(height: AppSpacing.sm),
          const Text('The kiosk will return automatically in 30 seconds.', style: TextStyle(color: Colors.white54, fontSize: 12)),
        ],
      )),
    )));
  }

  void _resetForNextSession() {
    _completionTimer?.cancel();
    setState(() { _showCompletion = false; _clearSessionState(); });
    context.go(AppRoutes.welcome);
  }

  Future<void> _startAutoSequence() async {
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null || _capturing || _autoSequenceActive || _connecting || _selectedCamera == null) {
      return;
    }
    final targetCount = _sessionTargetShotCount ?? event.settings.photosPerSession;
    if (_photos.length >= targetCount) return;

    setState(() {
      _autoSequenceActive = true;
      _error = null;
    });
    try {
      while (mounted && _photos.length < targetCount) {
        final shotNumber = _photos.length + 1;
        setState(() {
          _sequencePrompt = 'Get ready for photo $shotNumber of $targetCount!';
        });
        await _capture(partOfSequence: true);
        if (!mounted || _error != null) break;
        if (_photos.length < targetCount) {
          final delaySeconds = event.settings.interShotDelaySeconds.clamp(1, 10);
          setState(() {
            _sequencePrompt = 'Great shot! Next pose coming up…';
          });
          await Future<void>.delayed(Duration(seconds: delaySeconds));
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _autoSequenceActive = false;
          _sequencePrompt = _photos.length >= targetCount
              ? 'Your photo set is ready!'
              : 'Look at the camera and get ready to pose';
        });
      }
    }
  }

  Future<void> _capture({bool isRetake = false, bool partOfSequence = false}) async {
    final event = ref.read(eventControllerProvider).activeEvent;
    if (event == null || _capturing || _connecting || _selectedCamera == null) {
      return;
    }
    final targetCount = _sessionTargetShotCount ?? event.settings.photosPerSession;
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
      for (var seconds = event.settings.countdownSeconds; seconds > 0; seconds--) {
        if (!mounted) return;
        setState(() => _countdown = seconds);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (!mounted) return;
      setState(() {
        _countdown = 0;
        _showFlash = true;
      });
      unawaited(Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (mounted) setState(() => _showFlash = false);
      }));

      _sessionId ??= _uuid.v4();
      await _ensureSession(event);
      final tempPath = p.join(
        Directory.systemTemp.path,
        'ibs_${_uuid.v4()}.jpg',
      );
      try {
        await _driver.capturePhoto(outputPath: tempPath);
        final bytes = await File(tempPath).readAsBytes();
        final sequence = isRetake ? _photos.length - 1 : _photos.length;
        final fileName = ref.read(mediaStorageServiceProvider).generateUniqueFilename(
              prefix: 'photo_${sequence + 1}',
              extension: 'jpg',
            );
        final stored = await ref
            .read(mediaStorageServiceProvider)
            .writeSessionMediaAtomically(
              eventId: event.id,
              sessionId: _sessionId!,
              folder: SessionMediaFolder.original,
              fileName: fileName,
              bytes: bytes,
            );
        final captureId = _uuid.v4();
        final db = ref.read(studioDatabaseProvider);
        final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
        final previewSize = _driver.previewController?.value.previewSize;
        final oldId = isRetake ? _captureIds.last : null;
        await db.transaction(() async {
          final sessionRows = await db.customSelect(
            'SELECT state, event_id FROM sessions WHERE id = ? AND event_id = ? LIMIT 1',
            variables: [Variable.withString(_sessionId!), Variable.withString(event.id)],
          ).get();
          if (sessionRows.isEmpty || sessionRows.single.read<String>('state') != 'capturing') {
            throw StateError('This capture session is no longer active.');
          }
          if (isRetake) {
            final replaced = await db.customUpdate(
              'UPDATE captures SET is_selected = 0, updated_at = ? WHERE id = ? AND session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1',
              variables: [
                Variable.withInt(now),
                Variable.withString(oldId!),
                Variable.withString(_sessionId!),
                Variable.withString(event.id),
                Variable.withString('photo'),
              ],
              updates: {db.captures},
            );
            if (replaced != 1) throw StateError('The photo selected for retake is no longer available.');
          } else {
            final selectedRows = await db.customSelect(
              'SELECT COUNT(*) AS selected_count FROM captures WHERE session_id = ? AND event_id = ? AND media_type = ? AND is_selected = 1',
              variables: [Variable.withString(_sessionId!), Variable.withString(event.id), Variable.withString('photo')],
            ).getSingle();
            if (selectedRows.read<int>('selected_count') != sequence) {
              throw StateError('The photo sequence changed. Please retry this capture.');
            }
          }
          await db.customStatement(
            'INSERT INTO captures (id, session_id, event_id, sequence_index, media_type, original_path, edited_path, edit_recipe_json, is_selected, is_retaken, width_px, height_px, byte_size, checksum_sha256, created_at, updated_at) '
            'VALUES (?, ?, ?, ?, ?, ?, NULL, NULL, 1, ?, ?, ?, ?, ?, ?, ?)',
            [
              captureId,
              _sessionId,
              event.id,
              sequence,
              'photo',
              stored.relativePath,
              isRetake ? 1 : 0,
              previewSize?.width.round() ?? 0,
              previewSize?.height.round() ?? 0,
              stored.byteSize,
              stored.sha256Checksum,
              now,
              now,
            ],
          );
        });
        if (!mounted) return;
        if (isRetake) {
          _captureIds.removeLast();
          _photos.removeLast();
          if (_guestPhotoRecipes.isNotEmpty) _guestPhotoRecipes.removeLast();
          _retakesUsed++;
        }
        setState(() {
          _photos.add(stored);
          _captureIds.add(captureId);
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
    _photos.clear();
    _captureIds.clear();
    _sessionId = null;
    _sessionTargetShotCount = null;
    _sessionPersisted = false;
    _sessionTemplate = null;
    _compositionPath = null;
    _compositionRelativePath = null;
    _originalCompositionPath = null;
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

  Widget _buildGuestAdjustment(String label, double value, double min, double max, ValueChanged<double> onChanged, VoidCallback onChangeEnd) {
    final display = value.toStringAsFixed(2);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        Text(display, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      ]),
      Slider(value: value.clamp(min, max), min: min, max: max, onChanged: _filtering ? null : onChanged, onChangeEnd: (_) => onChangeEnd()),
    ]);
  }
  EditRecipe _currentGuestRecipe() => EditRecipe(filterId: _selectedGuestFilter, brightness: _guestBrightness, contrast: _guestContrast, saturation: _guestSaturation, warmth: _guestWarmth);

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
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final db = ref.read(studioDatabaseProvider);
    if (_captureIds.length != _guestPhotoRecipes.length) {
      throw StateError('The selected photo edits are out of sync with the session.');
    }
    await db.transaction(() async {
      for (var index = 0; index < _captureIds.length; index++) {
        final updated = await db.customUpdate(
          'UPDATE captures SET edit_recipe_json = ?, updated_at = ? WHERE id = ? AND session_id = ? AND event_id = ? AND is_selected = 1',
          variables: [
            Variable.withString(jsonEncode(_guestPhotoRecipes[index].toJson())),
            Variable.withInt(now),
            Variable.withString(_captureIds[index]),
            Variable.withString(sessionId),
            Variable.withString(event.id),
          ],
          updates: {db.captures},
        );
        if (updated != 1) throw StateError('A selected photo changed while saving its edit. Please retry.');
      }
    });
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
    return SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: Column(
        mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 48),
          const SizedBox(height: AppSpacing.sm),
          const Text('Your photos are ready!', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w700)),
          const SizedBox(height: AppSpacing.lg),
          if (_compositionPath != null) ...[
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Print preview', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
              TextButton.icon(
                onPressed: _filtering || _originalCompositionPath == null ? null : () => setState(() => _showBefore = !_showBefore),
                icon: Icon(_showBefore ? Icons.visibility : Icons.compare),
                label: Text(_showBefore ? 'Show edited' : 'Before / after'),
              ),
            ]),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
              child: Container(color: Colors.white, padding: const EdgeInsets.all(AppSpacing.sm),
                child: Image.file(File(_showBefore ? _originalCompositionPath! : _compositionPath!), key: ValueKey(_showBefore ? _originalCompositionPath : _compositionPath), fit: BoxFit.contain, width: double.infinity)),
            ),
            if (_showBefore) const Padding(padding: EdgeInsets.only(top: AppSpacing.xs), child: Text('Original composition', style: TextStyle(color: Colors.white54, fontSize: 12))),
          ],
          const SizedBox(height: AppSpacing.lg),
          Align(alignment: Alignment.centerLeft, child: Text('Edit photo ${_selectedGuestPhotoIndex + 1} of ${_photos.length}', style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600))),
          const SizedBox(height: AppSpacing.xs),
          const Align(alignment: Alignment.centerLeft, child: Text('Select a frame below. Adjustments apply only to that photo.', style: TextStyle(color: Colors.white60, fontSize: 12))),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(height: 94, child: ListView.separated(
            scrollDirection: Axis.horizontal, itemCount: _photos.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, index) => InkWell(
              onTap: _filtering ? null : () => _loadGuestRecipe(index),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(border: Border.all(color: index == _selectedGuestPhotoIndex ? Colors.white : Colors.transparent, width: 2), borderRadius: BorderRadius.circular(10)),
                child: ClipRRect(borderRadius: BorderRadius.circular(7), child: Stack(fit: StackFit.expand, children: [
                  Image.file(File(_photos[index].absolutePath), width: 78, height: 84, fit: BoxFit.cover),
                  Positioned(left: 4, bottom: 3, child: Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)), child: Text('${index + 1}', style: const TextStyle(color: Colors.white, fontSize: 11)))),
                ])),
              ),
            ),
          )),
          const SizedBox(height: AppSpacing.md),
          const Align(alignment: Alignment.centerLeft, child: Text('Choose your look', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600))),
          const SizedBox(height: AppSpacing.sm),
          if (_filtering) const LinearProgressIndicator(),
          Wrap(spacing: AppSpacing.xs, runSpacing: AppSpacing.xs, children: [
            for (final option in const [('none', 'Original'), ('vivid', 'Vivid'), ('warm', 'Warm'), ('cool', 'Cool'), ('mono', 'B&W'), ('sepia', 'Vintage')])
              ChoiceChip(label: Text(option.$2), selected: _selectedGuestFilter == option.$1, onSelected: _filtering ? null : (_) => _applyGuestFilter(event, option.$1)),
          ]),
          if (_filtering) const Padding(padding: EdgeInsets.only(top: AppSpacing.xs), child: Text('Updating your print preview...', style: TextStyle(color: Colors.white70))),
          const SizedBox(height: AppSpacing.md),
          _buildGuestAdjustment('Brightness', _guestBrightness, -0.5, 0.5, (value) => setState(() => _guestBrightness = value), () => _renderGuestEdits(event)),
          _buildGuestAdjustment('Contrast', _guestContrast, 0.5, 1.8, (value) => setState(() => _guestContrast = value), () => _renderGuestEdits(event)),
          _buildGuestAdjustment('Saturation', _guestSaturation, 0, 2, (value) => setState(() => _guestSaturation = value), () => _renderGuestEdits(event)),
          _buildGuestAdjustment('Warmth', _guestWarmth, -1, 1, (value) => setState(() => _guestWarmth = value), () => _renderGuestEdits(event)),
          Align(alignment: Alignment.centerRight, child: TextButton.icon(
            onPressed: _filtering ? null : () { setState(() { _guestBrightness = 0; _guestContrast = 1; _guestSaturation = 1; _guestWarmth = 0; _selectedGuestFilter = 'none'; _showBefore = false; }); if (_selectedGuestPhotoIndex < _guestPhotoRecipes.length) _guestPhotoRecipes[_selectedGuestPhotoIndex] = const EditRecipe(); _renderGuestEdits(event); },
            icon: const Icon(Icons.restart_alt), label: const Text('Reset this photo'),
          )),
          const SizedBox(height: AppSpacing.md),
          const SizedBox(height: AppSpacing.lg),
          Wrap(alignment: WrapAlignment.center, spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: [
            if (settings.allowRetakes && _retakesUsed < settings.maxRetakes)
              OutlinedButton.icon(onPressed: _capturing || _printing || _sharing ? null : () => _capture(isRetake: true), icon: const Icon(Icons.refresh), label: const Text('Retake Last Photo')),
            if (settings.qrSharingEnabled) FilledButton.icon(onPressed: _sharing || _filtering || _capturing ? null : () => _shareGuestPhoto(event), icon: const Icon(Icons.qr_code_2), label: Text(_sharing ? 'Preparing QR...' : 'Get Photo QR')),
            FilledButton.tonalIcon(onPressed: _printing || _filtering || _capturing ? null : () => _printGuestPhoto(event), icon: const Icon(Icons.print_outlined), label: Text(_printing ? 'Preparing Print...' : 'Print My Photos')),
          ]),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(onPressed: _capturing || _printing || _sharing || _filtering ? null : _finishSession, icon: const Icon(Icons.done_all), label: const Text('Done - Start New Session')),
        ],
      )),
    )));
  }

  Future<void> _applyGuestFilter(StudioEvent event, String filterId) async {
    if (_filtering || _selectedGuestPhotoIndex >= _guestPhotoRecipes.length) return;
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
    setState(() { _filtering = true; _showBefore = false; });
    final temporaryFiles = <File>[];
    try {
      await _persistGuestRecipes(event);
      final processor = ref.read(imageProcessorProvider);
      final processedPaths = <String>[];
      for (var index = 0; index < _photos.length; index++) {
        final photo = _photos[index];
        final recipe = _guestPhotoRecipes[index];
        final isNeutral = recipe.filterId == 'none' && recipe.brightness == 0 && recipe.contrast == 1 && recipe.saturation == 1 && recipe.warmth == 0;
        if (isNeutral) {
          processedPaths.add(photo.absolutePath);
          continue;
        }
        final tempPath = p.join(Directory.systemTemp.path, 'ibs_guest_edit_${_uuid.v4()}.jpg');
        temporaryFiles.add(File(tempPath));
        processedPaths.add(await processor.applyRecipe(originalFilePath: photo.absolutePath, outputFilePath: tempPath, recipe: recipe));
      }
      final tempComposition = p.join(Directory.systemTemp.path, 'ibs_guest_composition_${_uuid.v4()}.jpg');
      temporaryFiles.add(File(tempComposition));
      final storage = ref.read(mediaStorageServiceProvider);
      final backgroundPath = await resolveTemplateBackgroundPath(
        storage: storage,
        eventId: event.id,
        template: _sessionTemplate!,
      );
      final overlays = await resolveTemplateOverlayPaths(storage: storage, eventId: event.id, template: _sessionTemplate!);
      final result = await ref.read(templateCompositionServiceProvider).compose(
        template: _sessionTemplate!,
        photoPaths: processedPaths,
        outputPath: tempComposition,
        backgroundPath: backgroundPath,
        overlayAssetPaths: overlays,
      );
      final bytes = await File(result.outputPath).readAsBytes();
      final stored = await storage.writeSessionMediaAtomically(eventId: event.id, sessionId: _sessionId!, folder: SessionMediaFolder.finalOutput, fileName: 'composition_edit_${_uuid.v4()}.jpg', bytes: bytes);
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
      if (updated != 1) throw StateError('The session changed before the edited preview could be saved.');
      if (mounted) setState(() { _compositionPath = stored.absolutePath; _compositionRelativePath = stored.relativePath; });
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not update photo preview: $error')));
    } finally {
      for (final file in temporaryFiles) { if (await file.exists()) await file.delete(); }
      if (mounted) setState(() => _filtering = false);
    }
  }
  Future<void> _shareGuestPhoto(StudioEvent event) async {
    if (_sharing || _filtering || !event.settings.qrSharingEnabled || _sessionId == null || _compositionRelativePath == null) return;
    setState(() => _sharing = true);
    try {
      final url = await ref.read(localShareServerProvider).createShare(eventId: event.id, sessionId: _sessionId!, relativeFilePath: _compositionRelativePath!, lifetime: Duration(minutes: event.settings.qrExpiryMinutes.clamp(1, 1440)));
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Scan to Get Your Photo'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          QrImageView(data: url, size: 220),
          const SizedBox(height: AppSpacing.sm),
          const Text('Connect your phone to the same Wi-Fi network as the photo booth.'),
          SelectableText(url, textAlign: TextAlign.center),
          Text('Link expires in ${event.settings.qrExpiryMinutes} minutes.'),
        ]),
        actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Close'))],
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not prepare photo QR: $error')));
    } finally { if (mounted) setState(() => _sharing = false); }
  }

  Future<void> _printGuestPhoto(StudioEvent event) async {
    if (_printing || _filtering || _sessionId == null || _compositionRelativePath == null) return;
    setState(() => _printing = true);
    try {
      final queue = ref.read(printQueueManagerProvider);
      if (event.settings.printApprovalMode == PrintApprovalMode.guest) {
        if (!mounted) return;
        final approved = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Confirm Your Print'),
            content: Text('Print ${event.settings.defaultPrintCopies} ${event.settings.defaultPrintCopies == 1 ? 'copy' : 'copies'} of your photo?'),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Not now')),
              FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Approve & Print')),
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
            const SnackBar(content: Text('Print request sent to the booth attendant for approval.')),
          );
        }
        return;
      }
      if (job.status == PrintJobStatus.pending) {
        job = await queue.processJob(job.id, eventId: event.id) ?? job;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(
            job.status == PrintJobStatus.needsVerification
                ? 'Print submitted. Please collect your photo from the attendant.'
                : job.status == PrintJobStatus.failed
                    ? 'Print could not be submitted. Please ask the booth attendant.'
                    : 'Print request added to the booth queue.',
          )),
        );
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not queue print: $error')));
    } finally { if (mounted) setState(() => _printing = false); }
  }
  @override
  Widget build(BuildContext context) {
    final event = ref.watch(eventControllerProvider).activeEvent;
    final cameraController = _driver.previewController;
    final target = _sessionTargetShotCount ?? event?.settings.photosPerSession ?? 0;
    final ready = cameraController?.value.isInitialized == true;

    return Scaffold(
      backgroundColor: AppColors.charcoalInk,
      appBar: AppBar(
        backgroundColor: AppColors.charcoalInk,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: widget.isGuestMode ? 'Leave session' : 'Back',
          onPressed: _showCompletion ? _returnToWelcome : _leaveCaptureSafely,
          icon: const Icon(Icons.home_outlined),
        ),
        title: Text(event == null ? 'Photo Capture' : (widget.isGuestMode ? event.name : (_sessionId == null ? 'Capture • ${event.name}' : 'Resume Session • ${event.name}'))),
        actions: [
          IconButton(
            tooltip: 'Switch built-in camera',
            onPressed: _switchCamera,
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
            : _showCompletion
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
                          borderRadius: BorderRadius.circular(AppSpacing.radiusLg),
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
                                              const SizedBox(height: AppSpacing.md),
                                              OutlinedButton.icon(
                                                onPressed: _connecting ? null : () => _connectCamera(preferred: _selectedCamera),
                                                icon: const Icon(Icons.refresh),
                                                label: const Text('Connect Camera'),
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
                                    padding: const EdgeInsets.all(AppSpacing.md),
                                    color: Colors.red.shade900.withValues(alpha: .9),
                                    child: Text(
                                      _error!,
                                      style: const TextStyle(color: Colors.white),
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
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${_photos.length} / $target photos',
                              style: const TextStyle(color: Colors.white),
                            ),
                            Text(
                              _selectedCamera?.displayName ?? 'Camera not connected',
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        LinearProgressIndicator(
                          value: target == 0 ? 0 : _photos.length / target,
                          minHeight: 5,
                        ),
                        if (_composing) ...[
                          const SizedBox(height: AppSpacing.sm),
                          const Text('Creating print-ready composition…', style: TextStyle(color: Colors.white70)),
                        ],
                        const SizedBox(height: AppSpacing.md),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            if (_photos.isNotEmpty &&
                                event.settings.allowRetakes &&
                                _retakesUsed < event.settings.maxRetakes)
                              OutlinedButton.icon(
                                onPressed: _capturing || _autoSequenceActive ? null : () => _capture(isRetake: true),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retake Last'),
                              ),
                            if (_photos.length >= target)
                              OutlinedButton.icon(
                                onPressed: _capturing || _autoSequenceActive ? null : _finishSession,
                                icon: const Icon(Icons.check_circle_outline),
                                label: const Text('Finish & New Session'),
                              ),
                            if (_photos.length < target)
                              FilledButton.icon(
                                onPressed: !ready || _capturing || _autoSequenceActive || _composing
                                    ? null
                                    : (widget.isGuestMode ? _startAutoSequence : () => _startAutoSequence()),
                                icon: const Icon(Icons.camera_alt),
                                label: Text(
                                  _autoSequenceActive || _capturing
                                      ? 'Capturing…'
                                      : _photos.isEmpty
                                          ? 'Start $target-Photo Sequence'
                                          : 'Continue Sequence',
                                ),
                              ),
                            if (!widget.isGuestMode && _photos.length < target)
                              OutlinedButton.icon(
                                onPressed: !ready || _capturing || _autoSequenceActive || _composing
                                    ? null
                                    : () => _capture(),
                                icon: const Icon(Icons.camera_outlined),
                                label: const Text('Single Shot'),
                              ),
                          ],
                        ),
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
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
