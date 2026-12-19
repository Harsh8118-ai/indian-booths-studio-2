import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:camera/camera.dart';

import '../../domain/camera/camera_driver.dart';

/// Built-in mobile camera adapter backed by Flutter's endorsed CameraX
/// implementation on Android. DSLR devices are deliberately excluded.
///
/// Supports both photo and video recording plus hardware capability probing
/// for zoom, flash/torch, exposure offset, tap-to-focus, and quality presets.
class MobileCameraDriver implements CameraDriver {
  final StreamController<CameraHealthSnapshot> _statusController =
      StreamController<CameraHealthSnapshot>.broadcast();

  CameraHealthSnapshot _snapshot = const CameraHealthSnapshot(
    status: CameraConnectionStatus.disconnected,
    statusMessage: 'Built-in camera is not connected.',
  );
  CameraCapabilities _capabilities = const CameraCapabilities();
  List<CameraDescription> _available = const [];
  CameraController? _controller;
  bool _disposed = false;
  double _currentZoom = 1.0;
  StudioFlashMode _flashMode = StudioFlashMode.off;
  double _exposureOffset = 0.0;
  CameraQualityPreset _qualityPreset = CameraQualityPreset.veryHigh;

  CameraController? get previewController => _controller;
  List<CameraDeviceInfo> get discoveredDevices => _available
      .where((camera) => camera.lensDirection != CameraLensDirection.external)
      .map(_toDevice)
      .toList(growable: false);

  @override
  String get driverName => 'Flutter CameraX Built-in Camera';

  @override
  bool get isSupportedOnCurrentBuild => Platform.isAndroid;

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

  void _emitCurrent(CameraConnectionStatus status, String message,
      {bool isRecording = false}) {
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
        isRecording: isRecording,
      ),
    );
  }

  CameraDeviceInfo _toDevice(CameraDescription camera) {
    final front = camera.lensDirection == CameraLensDirection.front;
    return CameraDeviceInfo(
      id: camera.name,
      displayName: front ? 'Front built-in camera' : 'Rear built-in camera',
      category: front ? CameraCategory.builtInFront : CameraCategory.builtInRear,
      manufacturer: 'Device camera',
      supportsVideo: true,
    );
  }

  ResolutionPreset _toResolutionPreset(CameraQualityPreset preset) {
    switch (preset) {
      case CameraQualityPreset.standard:
        return ResolutionPreset.high;
      case CameraQualityPreset.high:
        return ResolutionPreset.veryHigh;
      case CameraQualityPreset.veryHigh:
        return ResolutionPreset.ultraHigh;
      case CameraQualityPreset.max:
        return ResolutionPreset.max;
    }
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

  @override
  Future<List<CameraDeviceInfo>> discoverCameras() async {
    if (!isSupportedOnCurrentBuild) {
      _setSnapshot(const CameraHealthSnapshot(
        status: CameraConnectionStatus.error,
        statusMessage: 'Built-in camera capture is currently enabled on Android only.',
      ));
      return const [];
    }
    _setSnapshot(const CameraHealthSnapshot(
      status: CameraConnectionStatus.discovering,
      statusMessage: 'Looking for built-in cameras…',
    ));
    try {
      _available = await availableCameras();
      final devices = discoveredDevices;
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.disconnected,
        statusMessage: devices.isEmpty
            ? 'No built-in camera was found on this device.'
            : '${devices.length} built-in camera(s) found.',
      ));
      return devices;
    } on CameraException catch (error) {
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.error,
        statusMessage: _friendlyCameraError(error),
      ));
      rethrow;
    }
  }

  @override
  Future<void> connect(
    CameraDeviceInfo device, {
    CameraQualityPreset qualityPreset = CameraQualityPreset.veryHigh,
    bool enableAudio = false,
  }) async {
    if (_disposed) throw StateError('Camera driver has been disposed.');
    final description = _available.cast<CameraDescription?>().firstWhere(
          (camera) => camera?.name == device.id,
          orElse: () => null,
        );
    if (description == null ||
        description.lensDirection == CameraLensDirection.external) {
      throw ArgumentError('The selected device is not a supported built-in camera.');
    }

    await disconnect();
    _qualityPreset = qualityPreset;
    _setSnapshot(CameraHealthSnapshot(
      status: CameraConnectionStatus.connecting,
      statusMessage: 'Connecting to ${device.displayName}…',
      activeDevice: device,
      qualityPreset: qualityPreset,
    ));

    final controller = CameraController(
      description,
      _toResolutionPreset(qualityPreset),
      enableAudio: enableAudio,
    );
    _controller = controller;
    try {
      await controller.initialize();
      await _probeCapabilities(controller, description);
      _currentZoom = _capabilities.minZoom;
      _exposureOffset = 0.0;
      _flashMode = StudioFlashMode.off;
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.ready,
        statusMessage: '${device.displayName} is ready.',
        activeDevice: device,
        capabilities: _capabilities,
        currentZoom: _currentZoom,
        flashMode: _flashMode,
        exposureOffset: _exposureOffset,
        qualityPreset: _qualityPreset,
      ));
    } on CameraException catch (error) {
      _controller = null;
      _capabilities = const CameraCapabilities();
      await controller.dispose();
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.error,
        statusMessage: _friendlyCameraError(error),
        activeDevice: device,
      ));
      rethrow;
    }
  }

  Future<void> _probeCapabilities(
    CameraController controller,
    CameraDescription description,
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

    final isRear = description.lensDirection == CameraLensDirection.back;
    _capabilities = CameraCapabilities(
      supportsPhoto: true,
      supportsVideo: true,
      supportsZoom: supportsZoom,
      minZoom: minZoom,
      maxZoom: maxZoom,
      supportsFlash: isRear,
      supportsTorch: isRear,
      supportsExposure: supportsExposure,
      minExposureOffset: minExposure,
      maxExposureOffset: maxExposure,
      supportsTapToFocus: true,
      supportsQualitySelection: true,
    );
  }

  @override
  Future<void> disconnect() async {
    final controller = _controller;
    _controller = null;
    _capabilities = const CameraCapabilities();
    if (controller != null) {
      try {
        if (controller.value.isRecordingVideo) {
          await controller.stopVideoRecording();
        }
      } catch (_) {}
      await controller.dispose();
    }
    if (!_disposed) {
      _setSnapshot(const CameraHealthSnapshot(
        status: CameraConnectionStatus.disconnected,
        statusMessage: 'Built-in camera disconnected.',
      ));
    }
  }

  @override
  Future<String> capturePhoto({required String outputPath}) async {
    final controller = _requireReadyController();
    if (controller.value.isTakingPicture) {
      throw StateError('A photo capture is already in progress.');
    }
    if (controller.value.isRecordingVideo) {
      throw StateError('Cannot capture a still photo while recording video.');
    }
    _emitCurrent(CameraConnectionStatus.capturing, 'Capturing photo…');
    try {
      final image = await controller.takePicture();
      await image.saveTo(outputPath);
      _emitCurrent(CameraConnectionStatus.ready, 'Photo captured successfully.');
      return outputPath;
    } on CameraException catch (error) {
      _emitCurrent(CameraConnectionStatus.error, _friendlyCameraError(error));
      rethrow;
    }
  }

  @override
  Future<void> startVideoRecording() async {
    final controller = _requireReadyController();
    if (controller.value.isRecordingVideo) return;
    try {
      await controller.startVideoRecording();
      _emitCurrent(
        CameraConnectionStatus.recording,
        'Recording video…',
        isRecording: true,
      );
    } on CameraException catch (error) {
      _emitCurrent(CameraConnectionStatus.error, _friendlyCameraError(error));
      rethrow;
    }
  }

  @override
  Future<String> stopVideoRecording({required String outputPath}) async {
    final controller = _requireReadyController();
    if (!controller.value.isRecordingVideo) {
      throw StateError('No active video recording to stop.');
    }
    try {
      final file = await controller.stopVideoRecording();
      await file.saveTo(outputPath);
      _emitCurrent(CameraConnectionStatus.ready, 'Video saved successfully.');
      return outputPath;
    } on CameraException catch (error) {
      _emitCurrent(CameraConnectionStatus.error, _friendlyCameraError(error));
      rethrow;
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
      controller.value.isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Zoom set to ${clamped.toStringAsFixed(1)}×.',
      isRecording: controller.value.isRecordingVideo,
    );
  }

  @override
  Future<void> setFlashMode(StudioFlashMode mode) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsFlash && mode != StudioFlashMode.off) return;
    await controller.setFlashMode(_toPluginFlashMode(mode));
    _flashMode = mode;
    _emitCurrent(
      controller.value.isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Flash mode updated.',
      isRecording: controller.value.isRecordingVideo,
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
      controller.value.isRecordingVideo
          ? CameraConnectionStatus.recording
          : CameraConnectionStatus.ready,
      'Exposure adjusted.',
      isRecording: controller.value.isRecordingVideo,
    );
  }

  @override
  Future<void> setFocusPoint({required double x, required double y}) async {
    final controller = _requireReadyController();
    if (!_capabilities.supportsTapToFocus) return;
    final point = Offset(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0));
    await controller.setFocusPoint(point);
    await controller.setExposurePoint(point);
  }

  CameraController _requireReadyController() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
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
    if (controller != null) {
      try {
        if (controller.value.isRecordingVideo) {
          await controller.stopVideoRecording();
        }
      } catch (_) {}
      await controller.dispose();
    }
    await _statusController.close();
  }
}
