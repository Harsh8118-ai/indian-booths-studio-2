import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

import '../../domain/camera/camera_driver.dart';
import '../../domain/storage/storage_engine.dart';

/// Raw hardware capability probe returned by platform camera APIs (Camera2 on
/// Android). Missing/unverified entries stay `false`.
class ProbedCameraHardware {
  const ProbedCameraHardware({
    this.verified = false,
    this.supportsPhoto = false,
    this.supportsVideo = false,
    this.supportsFlash = false,
    this.supportsTorch = false,
    this.torchVerified = false,
    this.supportsTapToFocus = false,
    this.supportsExposurePoint = false,
    this.supportsQualitySelection = false,
    this.maxPhotoShortEdgePx,
    this.maxVideoShortEdgePx,
    this.supportedPhotoShortEdges = const <int>[],
    this.supportedVideoShortEdges = const <int>[],
  });

  final bool verified;
  final bool supportsPhoto;
  final bool supportsVideo;
  final bool supportsFlash;
  final bool supportsTorch;
  final bool torchVerified;
  final bool supportsTapToFocus;
  final bool supportsExposurePoint;
  final bool supportsQualitySelection;
  final int? maxPhotoShortEdgePx;
  final int? maxVideoShortEdgePx;
  final List<int> supportedPhotoShortEdges;
  final List<int> supportedVideoShortEdges;
}

/// Minimal abstraction over a camera session controller so [MobileCameraDriver]
/// state guards, mutual exclusion, preset fallback, audio denial, and recovery
/// can be unit tested without a physical device.
abstract interface class CameraControllerHandle {
  bool get isInitialized;
  bool get isTakingPicture;
  bool get isRecordingVideo;
  Size? get previewSize;
  CameraController? get nativeController;

  Future<void> initialize();
  Future<void> dispose();
  Future<double> getMinZoomLevel();
  Future<double> getMaxZoomLevel();
  Future<double> getMinExposureOffset();
  Future<double> getMaxExposureOffset();
  Future<void> setZoomLevel(double zoom);
  Future<void> setFlashMode(FlashMode mode);
  Future<void> setExposureOffset(double offset);
  Future<void> setFocusPoint(Offset point);
  Future<void> setExposurePoint(Offset point);
  Future<String> takePictureAndSave(String outputPath);
  Future<void> startVideoRecording();
  Future<String> stopVideoRecordingAndSave(String outputPath);
}

abstract interface class CameraPlatformBackend {
  bool get isSupportedOnCurrentBuild;
  Future<List<CameraDescription>> listAvailableCameras();
  Future<ProbedCameraHardware> probeHardware(CameraDescription description);
  CameraControllerHandle createController(
    CameraDescription description,
    ResolutionPreset preset, {
    required bool enableAudio,
  });
}

class _FlutterCameraControllerHandle implements CameraControllerHandle {
  _FlutterCameraControllerHandle(this._controller);

  final CameraController _controller;

  @override
  bool get isInitialized => _controller.value.isInitialized;

  @override
  bool get isTakingPicture => _controller.value.isTakingPicture;

  @override
  bool get isRecordingVideo => _controller.value.isRecordingVideo;

  @override
  Size? get previewSize => _controller.value.previewSize;

  @override
  CameraController? get nativeController => _controller;

  @override
  Future<void> initialize() => _controller.initialize();

  @override
  Future<void> dispose() => _controller.dispose();

  @override
  Future<double> getMinZoomLevel() => _controller.getMinZoomLevel();

  @override
  Future<double> getMaxZoomLevel() => _controller.getMaxZoomLevel();

  @override
  Future<double> getMinExposureOffset() => _controller.getMinExposureOffset();

  @override
  Future<double> getMaxExposureOffset() => _controller.getMaxExposureOffset();

  @override
  Future<void> setZoomLevel(double zoom) => _controller.setZoomLevel(zoom);

  @override
  Future<void> setFlashMode(FlashMode mode) => _controller.setFlashMode(mode);

  @override
  Future<void> setExposureOffset(double offset) =>
      _controller.setExposureOffset(offset);

  @override
  Future<void> setFocusPoint(Offset point) => _controller.setFocusPoint(point);

  @override
  Future<void> setExposurePoint(Offset point) =>
      _controller.setExposurePoint(point);

  @override
  Future<String> takePictureAndSave(String outputPath) async {
    final file = await _controller.takePicture();
    await file.saveTo(outputPath);
    return outputPath;
  }

  @override
  Future<void> startVideoRecording() => _controller.startVideoRecording();

  @override
  Future<String> stopVideoRecordingAndSave(String outputPath) async {
    final file = await _controller.stopVideoRecording();
    await file.saveTo(outputPath);
    return outputPath;
  }
}

class _FlutterCameraPlatformBackend implements CameraPlatformBackend {
  static const MethodChannel _capabilitiesChannel = MethodChannel(
    'com.indianbooths.studio/camera_capabilities',
  );

  @override
  bool get isSupportedOnCurrentBuild => Platform.isAndroid;

  @override
  Future<List<CameraDescription>> listAvailableCameras() => availableCameras();

  @override
  Future<ProbedCameraHardware> probeHardware(
    CameraDescription description,
  ) async {
    if (!Platform.isAndroid) {
      return const ProbedCameraHardware();
    }
    try {
      final raw = await _capabilitiesChannel.invokeMapMethod<String, dynamic>(
        'probeCamera',
        <String, Object>{'cameraId': description.name},
      );
      if (raw == null || raw['verified'] != true) {
        return const ProbedCameraHardware();
      }
      final maxPhoto = (raw['maxPhotoHeight'] as num?)?.toInt();
      final maxVideo = (raw['maxVideoHeight'] as num?)?.toInt();
      final photoEdges =
          (raw['supportedPhotoShortEdges'] as List?)
              ?.whereType<num>()
              .map((value) => value.toInt())
              .where((value) => value > 0)
              .toSet()
              .toList() ??
          const <int>[];
      final videoEdges =
          (raw['supportedVideoShortEdges'] as List?)
              ?.whereType<num>()
              .map((value) => value.toInt())
              .where((value) => value > 0)
              .toSet()
              .toList() ??
          const <int>[];
      return ProbedCameraHardware(
        verified: true,
        supportsPhoto: raw['supportsPhoto'] == true,
        supportsVideo: raw['supportsVideo'] == true,
        supportsFlash: raw['supportsFlash'] == true,
        // Never assume continuous torch support from FLASH_INFO_AVAILABLE alone.
        supportsTorch:
            raw['torchVerified'] == true && raw['supportsTorch'] == true,
        torchVerified: raw['torchVerified'] == true,
        supportsTapToFocus: raw['supportsTapToFocus'] == true,
        supportsExposurePoint: raw['supportsExposurePoint'] == true,
        supportsQualitySelection: raw['supportsQualitySelection'] == true,
        maxPhotoShortEdgePx: (maxPhoto != null && maxPhoto > 0)
            ? maxPhoto
            : null,
        maxVideoShortEdgePx: (maxVideo != null && maxVideo > 0)
            ? maxVideo
            : null,
        supportedPhotoShortEdges: photoEdges,
        supportedVideoShortEdges: videoEdges,
      );
    } catch (_) {
      // Never guess unsupported features when Camera2 probing is unavailable.
      return const ProbedCameraHardware();
    }
  }

  @override
  CameraControllerHandle createController(
    CameraDescription description,
    ResolutionPreset preset, {
    required bool enableAudio,
  }) {
    return _FlutterCameraControllerHandle(
      CameraController(description, preset, enableAudio: enableAudio),
    );
  }
}

/// Built-in mobile camera adapter backed by Flutter's endorsed CameraX
/// implementation on Android. DSLR devices are deliberately excluded.
///
/// Enforces strict photo/video mutual exclusion, serialized camera operations,
/// active-recording protection during disconnect/reconnect, storage checks
/// prior to video capture, honest hardware capability probing, and resolution
/// preset fallback.
class MobileCameraDriver implements CameraDriver {
  MobileCameraDriver({
    CameraPlatformBackend? backend,
    this._storageEngine,
    this.minimumVideoFreeBytes = 512 * 1024 * 1024,
  }) : _backend = backend ?? _FlutterCameraPlatformBackend();

  final CameraPlatformBackend _backend;
  final StorageEngine? _storageEngine;
  final int minimumVideoFreeBytes;

  final StreamController<CameraHealthSnapshot> _statusController =
      StreamController<CameraHealthSnapshot>.broadcast();

  CameraHealthSnapshot _snapshot = const CameraHealthSnapshot(
    status: CameraConnectionStatus.disconnected,
    statusMessage: 'Built-in camera is not connected.',
  );
  CameraCapabilities _capabilities = const CameraCapabilities();
  List<CameraDescription> _available = const [];
  final Map<String, ProbedCameraHardware> _probedCache = {};
  CameraControllerHandle? _controller;
  bool _disposed = false;
  String? _activeOperation;
  bool _isCapturingPhoto = false;
  bool _isRecordingVideo = false;
  bool _isAudioEnabled = false;
  bool _audioPermissionDenied = false;
  double _currentZoom = 1.0;
  StudioFlashMode _flashMode = StudioFlashMode.off;
  double _exposureOffset = 0.0;
  CameraQualityPreset _qualityPreset = CameraQualityPreset.veryHigh;
  CameraQualityPreset? _requestedQualityPreset;
  String? _warningMessage;

  CameraController? get previewController => _controller?.nativeController;

  bool get isRecordingVideo =>
      _isRecordingVideo || (_controller?.isRecordingVideo ?? false);

  bool get isCapturingPhoto =>
      _isCapturingPhoto || (_controller?.isTakingPicture ?? false);

  bool get isBusy => _activeOperation != null;

  List<CameraDeviceInfo> get discoveredDevices => _available
      .where((camera) => camera.lensDirection != CameraLensDirection.external)
      .map(_toDevice)
      .toList(growable: false);

  @override
  String get driverName => 'Flutter CameraX Built-in Camera';

  @override
  bool get isSupportedOnCurrentBuild => _backend.isSupportedOnCurrentBuild;

  @override
  CameraCapabilities get capabilities => _capabilities;

  @override
  CameraHealthSnapshot get currentSnapshot => _snapshot;

  @override
  Stream<CameraHealthSnapshot> get statusStream => _statusController.stream;

  void _setSnapshot(CameraHealthSnapshot value) {
    _snapshot = value;
    if (!_statusController.isClosed) _statusController.add(value);
  }

  void _emitCurrent(
    CameraConnectionStatus status,
    String message, {
    bool? isRecording,
    String? warningMessage,
  }) {
    final previewSize = _controller?.previewSize;
    _setSnapshot(
      CameraHealthSnapshot(
        status: status,
        statusMessage: message,
        activeDevice: _snapshot.activeDevice,
        capabilities: _capabilities,
        currentZoom: _currentZoom,
        flashMode: _flashMode,
        exposureOffset: _exposureOffset,
        qualityPreset: _qualityPreset,
        requestedQualityPreset: _requestedQualityPreset,
        previewWidthPx: previewSize?.width.round(),
        previewHeightPx: previewSize?.height.round(),
        isRecording: isRecording ?? isRecordingVideo,
        isAudioEnabled: _isAudioEnabled,
        audioPermissionDenied: _audioPermissionDenied,
        warningMessage: warningMessage ?? _warningMessage,
      ),
    );
  }

  CameraDeviceInfo _toDevice(CameraDescription camera) {
    final front = camera.lensDirection == CameraLensDirection.front;
    final probed = _probedCache[camera.name];
    return CameraDeviceInfo(
      id: camera.name,
      displayName: front ? 'Front built-in camera' : 'Rear built-in camera',
      category: front
          ? CameraCategory.builtInFront
          : CameraCategory.builtInRear,
      manufacturer: 'Device camera',
      // Do not assume video support unless hardware probing verified it.
      supportsVideo: probed?.verified == true && probed!.supportsVideo,
    );
  }

  /// Maps target tiers to Flutter [ResolutionPreset] requests. Output
  /// resolution is NOT guaranteed and must be checked from captured media.
  ResolutionPreset _toResolutionPreset(CameraQualityPreset preset) {
    switch (preset) {
      case CameraQualityPreset.standard:
        return ResolutionPreset.high; // ~720p request
      case CameraQualityPreset.high:
        return ResolutionPreset.veryHigh; // ~1080p request
      case CameraQualityPreset.veryHigh:
        return ResolutionPreset.ultraHigh; // ~2160p/4K request
      case CameraQualityPreset.max:
        return ResolutionPreset.max; // highest sensor request
    }
  }

  /// Conservatively derives selectable presets from explicitly probed stream
  /// short-edge sizes rather than assuming every tier below `max` exists.
  List<CameraQualityPreset> _supportedPresetsFor(ProbedCameraHardware probed) {
    if (!probed.verified) {
      return const <CameraQualityPreset>[];
    }
    final explicitEdges = <int>{
      ...probed.supportedPhotoShortEdges,
      ...probed.supportedVideoShortEdges,
    };
    if (explicitEdges.isEmpty) {
      // Do not infer selectable tiers solely from a single max dimension.
      return const <CameraQualityPreset>[];
    }
    final presets = <CameraQualityPreset>[];
    if (explicitEdges.contains(720)) {
      presets.add(CameraQualityPreset.standard);
    }
    if (explicitEdges.contains(1080)) {
      presets.add(CameraQualityPreset.high);
    }
    if (explicitEdges.contains(2160)) {
      presets.add(CameraQualityPreset.veryHigh);
    }
    presets.add(CameraQualityPreset.max);
    return List<CameraQualityPreset>.unmodifiable(presets);
  }

  List<CameraQualityPreset> _buildFallbackChain(
    CameraQualityPreset requested,
    ProbedCameraHardware probed,
  ) {
    final supported = _supportedPresetsFor(probed);
    final descending = <CameraQualityPreset>[
      if (requested == CameraQualityPreset.max) CameraQualityPreset.max,
      if (requested == CameraQualityPreset.max ||
          requested == CameraQualityPreset.veryHigh)
        CameraQualityPreset.veryHigh,
      if (requested == CameraQualityPreset.max ||
          requested == CameraQualityPreset.veryHigh ||
          requested == CameraQualityPreset.high)
        CameraQualityPreset.high,
      CameraQualityPreset.standard,
    ];
    if (supported.isEmpty) {
      return descending;
    }
    final filtered = descending.where(supported.contains).toList();
    return filtered.isEmpty ? <CameraQualityPreset>[supported.last] : filtered;
  }

  FlashMode _toPluginFlashMode(StudioFlashMode mode) {
    switch (mode) {
      case StudioFlashMode.off:
        return FlashMode.off;
      case StudioFlashMode.auto:
        return FlashMode.auto;
      case StudioFlashMode.always:
        return FlashMode.always;
      case StudioFlashMode.torch:
        return FlashMode.torch;
    }
  }

  void _acquireOperation(String name) {
    if (_disposed) {
      throw StateError('Camera driver has been disposed.');
    }
    if (_activeOperation != null) {
      throw CameraBusyException(
        'Camera is busy with "$_activeOperation". Please wait before starting "$name".',
      );
    }
    _activeOperation = name;
  }

  void _releaseOperation(String name) {
    if (_activeOperation == name) {
      _activeOperation = null;
    }
  }

  bool _isAudioPermissionError(CameraException error) {
    return error.code == 'AudioAccessDenied' ||
        error.code == 'AudioAccessDeniedWithoutPrompt' ||
        error.code == 'AudioAccessRestricted';
  }

  bool _isCameraPermissionError(CameraException error) {
    return error.code == 'CameraAccessDenied' ||
        error.code == 'CameraAccessDeniedWithoutPrompt' ||
        error.code == 'CameraAccessRestricted';
  }

  @override
  Future<List<CameraDeviceInfo>> discoverCameras() async {
    if (!isSupportedOnCurrentBuild) {
      _setSnapshot(
        const CameraHealthSnapshot(
          status: CameraConnectionStatus.error,
          statusMessage:
              'Built-in camera capture is currently enabled on Android only.',
        ),
      );
      return const [];
    }
    if (isRecordingVideo) {
      throw CameraActiveRecordingException(
        'Cannot re-scan cameras while a video recording is active.',
      );
    }
    _acquireOperation('discover');
    try {
      _setSnapshot(
        const CameraHealthSnapshot(
          status: CameraConnectionStatus.discovering,
          statusMessage: 'Looking for built-in cameras…',
        ),
      );
      _available = await _backend.listAvailableCameras();
      _probedCache.clear();
      for (final cam in _available) {
        if (cam.lensDirection == CameraLensDirection.external) continue;
        _probedCache[cam.name] = await _backend.probeHardware(cam);
      }
      final devices = discoveredDevices;
      _setSnapshot(
        CameraHealthSnapshot(
          status: CameraConnectionStatus.disconnected,
          statusMessage: devices.isEmpty
              ? 'No built-in camera was found on this device.'
              : '${devices.length} built-in camera(s) found.',
        ),
      );
      return devices;
    } on CameraException catch (error) {
      _setSnapshot(
        CameraHealthSnapshot(
          status: CameraConnectionStatus.error,
          statusMessage: _friendlyCameraError(error),
        ),
      );
      rethrow;
    } finally {
      _releaseOperation('discover');
    }
  }

  @override
  Future<void> connect(
    CameraDeviceInfo device, {
    CameraQualityPreset qualityPreset = CameraQualityPreset.veryHigh,
    bool enableAudio = false,
    bool fallbackWithoutAudio = false,
  }) async {
    if (_disposed) throw StateError('Camera driver has been disposed.');
    if (isRecordingVideo) {
      throw CameraActiveRecordingException(
        'Cannot connect or switch cameras while video recording is active. Stop and save the recording first.',
      );
    }
    if (isCapturingPhoto) {
      throw CameraBusyException(
        'Cannot switch or reconnect cameras while a photo capture is in progress.',
      );
    }
    final description = _available.cast<CameraDescription?>().firstWhere(
      (camera) => camera?.name == device.id,
      orElse: () => null,
    );
    if (description == null ||
        description.lensDirection == CameraLensDirection.external) {
      throw ArgumentError(
        'The selected device is not a supported built-in camera.',
      );
    }

    _acquireOperation('connect');
    try {
      await _disconnectInternal(abortActiveRecording: false);

      final probed =
          _probedCache[description.name] ??
          await _backend.probeHardware(description);
      _probedCache[description.name] = probed;

      _requestedQualityPreset = qualityPreset;
      _audioPermissionDenied = false;
      _warningMessage = null;
      _isAudioEnabled = false;

      final candidates = _buildFallbackChain(qualityPreset, probed);
      var audioEnabled = enableAudio;
      CameraException? lastError;

      for (final candidatePreset in candidates) {
        _setSnapshot(
          CameraHealthSnapshot(
            status: CameraConnectionStatus.connecting,
            statusMessage: 'Connecting to ${device.displayName}…',
            activeDevice: device,
            qualityPreset: candidatePreset,
            requestedQualityPreset: qualityPreset,
          ),
        );

        CameraControllerHandle? handle;
        try {
          handle = _backend.createController(
            description,
            _toResolutionPreset(candidatePreset),
            enableAudio: audioEnabled,
          );
          await handle.initialize();
          _controller = handle;
          _qualityPreset = candidatePreset;
          _isAudioEnabled = audioEnabled;
          await _probeCapabilities(handle, probed, candidatePreset);
          _currentZoom = _capabilities.minZoom;
          _exposureOffset = 0.0;
          _flashMode = StudioFlashMode.off;

          final warnings = <String>[];
          if (candidatePreset != qualityPreset) {
            warnings.add(
              'Requested ${qualityPreset.label} is unavailable; using ${candidatePreset.label}.',
            );
          }
          if (_audioPermissionDenied) {
            warnings.add(
              'Microphone permission was denied. Video will record without audio.',
            );
          }
          if (!probed.verified) {
            warnings.add(
              'Hardware capability probing is unavailable; flash, torch, video, and focus controls stay disabled until verified on-device.',
            );
          } else {
            warnings.add(
              'Camera capabilities are probed from platform metadata and have not been runtime-tested on this device.',
            );
          }
          _warningMessage = warnings.isEmpty ? null : warnings.join(' ');
          final previewSize = handle.previewSize;
          _setSnapshot(
            CameraHealthSnapshot(
              status: CameraConnectionStatus.ready,
              statusMessage: '${device.displayName} is ready.',
              activeDevice: _toDevice(description),
              capabilities: _capabilities,
              currentZoom: _currentZoom,
              flashMode: _flashMode,
              exposureOffset: _exposureOffset,
              qualityPreset: _qualityPreset,
              requestedQualityPreset: _requestedQualityPreset,
              previewWidthPx: previewSize?.width.round(),
              previewHeightPx: previewSize?.height.round(),
              isAudioEnabled: _isAudioEnabled,
              audioPermissionDenied: _audioPermissionDenied,
              warningMessage: _warningMessage,
            ),
          );
          return;
        } on CameraException catch (error) {
          if (handle != null) {
            try {
              await handle.dispose();
            } catch (_) {}
          }
          _controller = null;
          _capabilities = const CameraCapabilities();

          if (_isAudioPermissionError(error)) {
            _audioPermissionDenied = true;
            if (fallbackWithoutAudio && audioEnabled) {
              audioEnabled = false;
              lastError = error;
              // Retry the same preset with audio disabled.
              try {
                final silentHandle = _backend.createController(
                  description,
                  _toResolutionPreset(candidatePreset),
                  enableAudio: false,
                );
                await silentHandle.initialize();
                _controller = silentHandle;
                _qualityPreset = candidatePreset;
                _isAudioEnabled = false;
                await _probeCapabilities(silentHandle, probed, candidatePreset);
                _currentZoom = _capabilities.minZoom;
                _exposureOffset = 0.0;
                _flashMode = StudioFlashMode.off;
                _warningMessage = 'Microphone permission was denied. Video will record without audio.';
                final previewSize = silentHandle.previewSize;
                _setSnapshot(
                  CameraHealthSnapshot(
                    status: CameraConnectionStatus.ready,
                    statusMessage:
                        '${device.displayName} is ready (microphone disabled).',
                    activeDevice: _toDevice(description),
                    capabilities: _capabilities,
                    currentZoom: _currentZoom,
                    flashMode: _flashMode,
                    exposureOffset: _exposureOffset,
                    qualityPreset: _qualityPreset,
                    requestedQualityPreset: _requestedQualityPreset,
                    previewWidthPx: previewSize?.width.round(),
                    previewHeightPx: previewSize?.height.round(),
                    isAudioEnabled: false,
                    audioPermissionDenied: true,
                    warningMessage: _warningMessage,
                  ),
                );
                return;
              } on CameraException catch (silentError) {
                lastError = silentError;
                continue;
              }
            }
            final message = _friendlyCameraError(error);
            _setSnapshot(
              CameraHealthSnapshot(
                status: CameraConnectionStatus.error,
                statusMessage: message,
                activeDevice: device,
                audioPermissionDenied: true,
              ),
            );
            throw CameraPermissionDeniedException(
              message: message,
              isAudio: true,
            );
          }

          if (_isCameraPermissionError(error)) {
            final message = _friendlyCameraError(error);
            _setSnapshot(
              CameraHealthSnapshot(
                status: CameraConnectionStatus.error,
                statusMessage: message,
                activeDevice: device,
              ),
            );
            throw CameraPermissionDeniedException(
              message: message,
              isAudio: false,
            );
          }

          lastError = error;
          // Continue down the fallback chain for resolution/config errors.
        }
      }

      final message = lastError == null
          ? 'Could not initialize ${device.displayName}.'
          : _friendlyCameraError(lastError);
      _setSnapshot(
        CameraHealthSnapshot(
          status: CameraConnectionStatus.error,
          statusMessage: message,
          activeDevice: device,
        ),
      );
      if (lastError != null) {
        throw lastError;
      }
      throw StateError(message);
    } finally {
      _releaseOperation('connect');
    }
  }

  Future<void> _probeCapabilities(
    CameraControllerHandle controller,
    ProbedCameraHardware probed,
    CameraQualityPreset activePreset,
  ) async {
    double minZoom = 1.0;
    double maxZoom = 1.0;
    bool supportsZoom = false;
    try {
      minZoom = await controller.getMinZoomLevel();
      maxZoom = await controller.getMaxZoomLevel();
      supportsZoom = maxZoom > minZoom;
    } catch (_) {}

    double minExposure = 0.0;
    double maxExposure = 0.0;
    bool supportsExposure = false;
    try {
      minExposure = await controller.getMinExposureOffset();
      maxExposure = await controller.getMaxExposureOffset();
      supportsExposure = maxExposure > minExposure;
    } catch (_) {}

    final supportedPresets = _supportedPresetsFor(probed);
    // Do not assume flash, torch, video, focus, or resolution switching unless
    // verified by platform hardware metadata. Continuous torch is never
    // inferred solely from flash unit presence (`FLASH_INFO_AVAILABLE`).
    _capabilities = CameraCapabilities(
      capabilitiesVerified: probed.verified,
      runtimeTested: false,
      torchVerified: probed.verified && probed.torchVerified,
      supportsPhoto: probed.verified
          ? probed.supportsPhoto
          : controller.isInitialized,
      supportsVideo: probed.verified ? probed.supportsVideo : false,
      supportsZoom: supportsZoom,
      minZoom: minZoom,
      maxZoom: maxZoom,
      supportsFlash: probed.verified && probed.supportsFlash,
      supportsTorch:
          probed.verified && probed.torchVerified && probed.supportsTorch,
      supportsExposure: supportsExposure,
      supportsExposurePoint: probed.verified && probed.supportsExposurePoint,
      minExposureOffset: minExposure,
      maxExposureOffset: maxExposure,
      supportsTapToFocus: probed.verified && probed.supportsTapToFocus,
      supportsQualitySelection:
          probed.verified &&
          probed.supportsQualitySelection &&
          supportedPresets.length > 1,
      supportedPresets: supportedPresets,
      maxPhotoShortEdgePx: probed.maxPhotoShortEdgePx,
      maxVideoShortEdgePx: probed.maxVideoShortEdgePx,
    );
    _qualityPreset = activePreset;
  }

  @override
  Future<void> disconnect({bool abortActiveRecording = false}) async {
    if (isRecordingVideo && !abortActiveRecording) {
      throw CameraActiveRecordingException(
        'Cannot disconnect camera while video recording is active. Stop and save the recording first.',
      );
    }
    _acquireOperation('disconnect');
    try {
      await _disconnectInternal(abortActiveRecording: abortActiveRecording);
    } finally {
      _releaseOperation('disconnect');
    }
  }

  Future<void> _disconnectInternal({required bool abortActiveRecording}) async {
    final controller = _controller;
    if (controller != null &&
        (_isRecordingVideo || controller.isRecordingVideo) &&
        !abortActiveRecording) {
      throw CameraActiveRecordingException(
        'Cannot disconnect camera while video recording is active.',
      );
    }
    _controller = null;
    _capabilities = const CameraCapabilities();
    _isRecordingVideo = false;
    _isCapturingPhoto = false;
    _isAudioEnabled = false;
    _warningMessage = null;
    if (controller != null) {
      try {
        if (controller.isRecordingVideo && abortActiveRecording) {
          await controller.stopVideoRecordingAndSave(
            '${Directory.systemTemp.path}/ibs_aborted_${DateTime.now().millisecondsSinceEpoch}.mp4',
          );
        }
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }
    if (!_disposed) {
      _setSnapshot(
        const CameraHealthSnapshot(
          status: CameraConnectionStatus.disconnected,
          statusMessage: 'Built-in camera disconnected.',
        ),
      );
    }
  }

  @override
  Future<String> capturePhoto({required String outputPath}) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsPhoto) {
      throw UnsupportedError(
        'Still photo capture is not supported by this camera.',
      );
    }
    if (isRecordingVideo) {
      throw CameraActiveRecordingException(
        'Cannot capture a still photo while recording video.',
      );
    }
    if (isCapturingPhoto) {
      throw CameraBusyException('A photo capture is already in progress.');
    }
    _acquireOperation('capturePhoto');
    _isCapturingPhoto = true;
    _emitCurrent(CameraConnectionStatus.capturing, 'Capturing photo…');
    try {
      await controller.takePictureAndSave(outputPath);
      _emitCurrent(
        CameraConnectionStatus.ready,
        'Photo captured successfully.',
      );
      return outputPath;
    } on CameraException catch (error) {
      _emitCurrent(CameraConnectionStatus.error, _friendlyCameraError(error));
      rethrow;
    } catch (error) {
      _emitCurrent(
        CameraConnectionStatus.error,
        'Photo capture failed: $error',
      );
      rethrow;
    } finally {
      _isCapturingPhoto = false;
      _releaseOperation('capturePhoto');
    }
  }

  @override
  Future<void> startVideoRecording() async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsVideo) {
      throw UnsupportedError(
        'Video recording is not supported or not verified on this camera.',
      );
    }
    if (isCapturingPhoto) {
      throw CameraBusyException(
        'Cannot start video recording while a photo capture is in progress.',
      );
    }
    if (isRecordingVideo) {
      throw CameraActiveRecordingException(
        'A video recording is already in progress.',
      );
    }
    _acquireOperation('startVideoRecording');
    try {
      String? storageWarning;
      final storageEngine = _storageEngine;
      if (storageEngine != null) {
        StorageHealthReport health;
        try {
          health = await storageEngine.checkStorageHealth();
        } catch (error) {
          final message =
              'Storage health check failed before video recording: $error';
          _emitCurrent(CameraConnectionStatus.error, message);
          throw CameraRecordingStorageException(message);
        }
        if (health.isCriticalBlock ||
            (health.availableBytes != null &&
                health.availableBytes! < minimumVideoFreeBytes)) {
          final availMb = health.availableBytes == null
              ? 'unknown'
              : '${(health.availableBytes! / (1024 * 1024)).floor()} MB';
          final message =
              'Insufficient storage to start video recording ($availMb free).';
          _emitCurrent(CameraConnectionStatus.error, message);
          throw CameraRecordingStorageException(message);
        }
        if (health.isLowStorageWarning) {
          storageWarning = 'Storage is running low. Keep video clips short.';
        } else if (!health.isCapacityVerified) {
          storageWarning =
              'Free storage capacity could not be verified before recording.';
        }
      }
      _warningMessage = storageWarning;
      await controller.startVideoRecording();
      _isRecordingVideo = true;
      _emitCurrent(
        CameraConnectionStatus.recording,
        _isAudioEnabled
            ? 'Recording video with audio…'
            : 'Recording video (no audio)…',
        isRecording: true,
        warningMessage: storageWarning,
      );
    } on CameraException catch (error) {
      _isRecordingVideo = false;
      _emitCurrent(CameraConnectionStatus.error, _friendlyCameraError(error));
      rethrow;
    } on CameraRecordingStorageException {
      _isRecordingVideo = false;
      rethrow;
    } catch (error) {
      _isRecordingVideo = false;
      _emitCurrent(
        CameraConnectionStatus.error,
        'Could not start video recording: $error',
      );
      rethrow;
    } finally {
      _releaseOperation('startVideoRecording');
    }
  }

  @override
  Future<String> stopVideoRecording({required String outputPath}) async {
    final controller = _requireReadyController();
    if (!isRecordingVideo) {
      throw StateError('No active video recording to stop.');
    }
    _acquireOperation('stopVideoRecording');
    try {
      await controller.stopVideoRecordingAndSave(outputPath);
      _isRecordingVideo = false;
      _emitCurrent(
        CameraConnectionStatus.ready,
        'Video saved successfully.',
        isRecording: false,
      );
      return outputPath;
    } on CameraException catch (error) {
      _isRecordingVideo = controller.isRecordingVideo;
      _emitCurrent(
        CameraConnectionStatus.error,
        'Recording could not be finalized: ${_friendlyCameraError(error)}',
        isRecording: _isRecordingVideo,
      );
      rethrow;
    } catch (error) {
      _isRecordingVideo = controller.isRecordingVideo;
      _emitCurrent(
        CameraConnectionStatus.error,
        'Recording could not be finalized: $error',
        isRecording: _isRecordingVideo,
      );
      rethrow;
    } finally {
      _releaseOperation('stopVideoRecording');
    }
  }

  @override
  Future<void> setZoomLevel(double zoom) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsZoom) return;
    final clamped = zoom.clamp(_capabilities.minZoom, _capabilities.maxZoom);
    await controller.setZoomLevel(clamped);
    _currentZoom = clamped;
    _emitCurrent(
      isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Zoom set to ${clamped.toStringAsFixed(1)}×.',
      isRecording: isRecordingVideo,
    );
  }

  @override
  Future<void> setFlashMode(StudioFlashMode mode) async {
    final controller = _requireReadyController();
    if (mode == StudioFlashMode.torch && !_capabilities.supportsTorch) return;
    if (mode != StudioFlashMode.off && !_capabilities.supportsFlash) return;
    await controller.setFlashMode(_toPluginFlashMode(mode));
    _flashMode = mode;
    _emitCurrent(
      isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Flash mode updated.',
      isRecording: isRecordingVideo,
    );
  }

  @override
  Future<void> setExposureOffset(double offset) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsExposure) return;
    final clamped = offset.clamp(
      _capabilities.minExposureOffset,
      _capabilities.maxExposureOffset,
    );
    await controller.setExposureOffset(clamped);
    _exposureOffset = clamped;
    _emitCurrent(
      isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Exposure adjusted.',
      isRecording: isRecordingVideo,
    );
  }

  @override
  Future<void> setFocusPoint({required double x, required double y}) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsTapToFocus) return;
    final point = Offset(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
    await controller.setFocusPoint(point);
    if (_capabilities.supportsExposurePoint) {
      await controller.setExposurePoint(point);
    }
  }

  CameraControllerHandle _requireReadyController() {
    final controller = _controller;
    if (controller == null || !controller.isInitialized) {
      throw StateError('Connect a built-in camera before operating it.');
    }
    return controller;
  }

  String _friendlyCameraError(CameraException error) {
    switch (error.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
        return 'Camera permission is denied. Allow camera access in device settings.';
      case 'CameraAccessRestricted':
        return 'Camera access is restricted on this device.';
      case 'AudioAccessDenied':
      case 'AudioAccessDeniedWithoutPrompt':
        return 'Microphone permission is denied. Allow microphone access in device settings to record audio.';
      case 'AudioAccessRestricted':
        return 'Microphone access is restricted on this device.';
      case 'CameraError':
        return error.description ?? 'The camera reported a hardware error.';
      default:
        return error.description ?? 'Camera error: ${error.code}.';
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    final controller = _controller;
    _controller = null;
    _isRecordingVideo = false;
    _isCapturingPhoto = false;
    if (controller != null) {
      try {
        if (controller.isRecordingVideo) {
          await controller.stopVideoRecordingAndSave(
            '${Directory.systemTemp.path}/ibs_disposed_${DateTime.now().millisecondsSinceEpoch}.mp4',
          );
        }
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    }
    await _statusController.close();
  }
}
