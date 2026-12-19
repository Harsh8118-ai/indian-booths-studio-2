import 'dart:async';

import '../../domain/camera/camera_driver.dart';

/// Honest placeholder camera driver when no hardware adapter is configured.
///
/// Does not fake previews, photos, or video; explicitly reports unsupported.
class UnconfiguredCameraDriver implements CameraDriver {
  final StreamController<CameraHealthSnapshot> _controller =
      StreamController<CameraHealthSnapshot>.broadcast();

  CameraHealthSnapshot _snapshot = const CameraHealthSnapshot(
    status: CameraConnectionStatus.unconfigured,
    statusMessage: 'Camera driver not initialized.',
  );

  @override
  String get driverName => 'Unconfigured Camera Adapter';

  @override
  bool get isSupportedOnCurrentBuild => false;

  @override
  CameraCapabilities get capabilities => const CameraCapabilities();

  @override
  CameraHealthSnapshot get currentSnapshot => _snapshot;

  @override
  Stream<CameraHealthSnapshot> get statusStream => _controller.stream;

  @override
  Future<List<CameraDeviceInfo>> discoverCameras() async =>
      const <CameraDeviceInfo>[];

  @override
  Future<void> connect(
    CameraDeviceInfo device, {
    CameraQualityPreset qualityPreset = CameraQualityPreset.veryHigh,
    bool enableAudio = false,
    bool fallbackWithoutAudio = false,
  }) async {
    _snapshot = const CameraHealthSnapshot(
      status: CameraConnectionStatus.error,
      statusMessage: 'Camera hardware driver is not configured.',
    );
    _controller.add(_snapshot);
    throw UnsupportedError('Camera connection is unavailable on this adapter.');
  }

  @override
  Future<void> disconnect({bool abortActiveRecording = false}) async {}

  @override
  Future<String> capturePhoto({required String outputPath}) async {
    throw UnsupportedError('Photo capture is unavailable on this adapter.');
  }

  @override
  Future<void> startVideoRecording() async {
    throw UnsupportedError('Video recording is unavailable on this adapter.');
  }

  @override
  Future<String> stopVideoRecording({required String outputPath}) async {
    throw UnsupportedError('Video recording is unavailable on this adapter.');
  }

  @override
  Future<void> setZoomLevel(double zoom) async {
    throw UnsupportedError('Zoom is unavailable on this adapter.');
  }

  @override
  Future<void> setFlashMode(StudioFlashMode mode) async {
    throw UnsupportedError('Flash control is unavailable on this adapter.');
  }

  @override
  Future<void> setExposureOffset(double offset) async {
    throw UnsupportedError('Exposure control is unavailable on this adapter.');
  }

  @override
  Future<void> setFocusPoint({required double x, required double y}) async {
    throw UnsupportedError('Tap-to-focus is unavailable on this adapter.');
  }

  void dispose() {
    _controller.close();
  }
}
