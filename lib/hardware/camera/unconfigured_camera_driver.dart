import 'dart:async';

import '../../domain/camera/camera_driver.dart';

/// Honest placeholder camera driver for Assignment 1 architecture shell.
///
/// Does not fake previews or captures; explicitly reports that hardware camera
/// integration is pending Phase 1A.
class UnconfiguredCameraDriver implements CameraDriver {
  final StreamController<CameraHealthSnapshot> _controller =
      StreamController<CameraHealthSnapshot>.broadcast();

  CameraHealthSnapshot _snapshot = const CameraHealthSnapshot(
    status: CameraConnectionStatus.unconfigured,
    statusMessage:
        'Camera driver not initialized (Phase 1A hardware integration pending).',
  );

  @override
  String get driverName => 'Unconfigured Camera Adapter';

  @override
  bool get isSupportedOnCurrentBuild => false;

  @override
  CameraHealthSnapshot get currentSnapshot => _snapshot;

  @override
  Stream<CameraHealthSnapshot> get statusStream => _controller.stream;

  @override
  Future<List<CameraDeviceInfo>> discoverCameras() async =>
      const <CameraDeviceInfo>[];

  @override
  Future<void> connect(CameraDeviceInfo device) async {
    _snapshot = const CameraHealthSnapshot(
      status: CameraConnectionStatus.error,
      statusMessage: 'Camera hardware driver is not integrated in this stage.',
    );
    _controller.add(_snapshot);
    throw UnsupportedError(
      'Camera connection is disabled until Phase 1A Camera Engine integration.',
    );
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<String> capturePhoto({required String outputPath}) async {
    throw UnsupportedError(
      'Photo capture is disabled until Phase 1A Camera Engine integration.',
    );
  }

  void dispose() {
    _controller.close();
  }
}
