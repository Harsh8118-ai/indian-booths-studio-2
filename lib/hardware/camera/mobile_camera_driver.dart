import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';

import '../../domain/camera/camera_driver.dart';

/// Built-in mobile camera adapter backed by Flutter's endorsed CameraX
/// implementation on Android. DSLR devices are deliberately excluded.
class MobileCameraDriver implements CameraDriver {
  final StreamController<CameraHealthSnapshot> _statusController =
      StreamController<CameraHealthSnapshot>.broadcast();

  CameraHealthSnapshot _snapshot = const CameraHealthSnapshot(
    status: CameraConnectionStatus.disconnected,
    statusMessage: 'Built-in camera is not connected.',
  );
  List<CameraDescription> _available = const [];
  CameraController? _controller;
  bool _disposed = false;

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
  CameraHealthSnapshot get currentSnapshot => _snapshot;

  @override
  Stream<CameraHealthSnapshot> get statusStream => _statusController.stream;

  void _setSnapshot(CameraHealthSnapshot value) {
    _snapshot = value;
    if (!_statusController.isClosed) _statusController.add(value);
  }

  CameraDeviceInfo _toDevice(CameraDescription camera) {
    final front = camera.lensDirection == CameraLensDirection.front;
    return CameraDeviceInfo(
      id: camera.name,
      displayName: front ? 'Front built-in camera' : 'Rear built-in camera',
      category: front ? CameraCategory.builtInFront : CameraCategory.builtInRear,
      manufacturer: 'Device camera',
    );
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
  Future<void> connect(CameraDeviceInfo device) async {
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
    _setSnapshot(CameraHealthSnapshot(
      status: CameraConnectionStatus.connecting,
      statusMessage: 'Connecting to ${device.displayName}…',
      activeDevice: device,
    ));
    final controller = CameraController(
      description,
      ResolutionPreset.veryHigh,
      enableAudio: false,
    );
    _controller = controller;
    try {
      await controller.initialize();
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.ready,
        statusMessage: '${device.displayName} is ready.',
        activeDevice: device,
      ));
    } on CameraException catch (error) {
      _controller = null;
      await controller.dispose();
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.error,
        statusMessage: _friendlyCameraError(error),
        activeDevice: device,
      ));
      rethrow;
    }
  }

  @override
  Future<void> disconnect() async {
    final controller = _controller;
    _controller = null;
    if (controller != null) await controller.dispose();
    if (!_disposed) {
      _setSnapshot(const CameraHealthSnapshot(
        status: CameraConnectionStatus.disconnected,
        statusMessage: 'Built-in camera disconnected.',
      ));
    }
  }

  @override
  Future<String> capturePhoto({required String outputPath}) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      throw StateError('Connect a built-in camera before capturing.');
    }
    if (controller.value.isTakingPicture) {
      throw StateError('A photo capture is already in progress.');
    }
    _setSnapshot(CameraHealthSnapshot(
      status: CameraConnectionStatus.capturing,
      statusMessage: 'Capturing photo…',
      activeDevice: _snapshot.activeDevice,
    ));
    try {
      final image = await controller.takePicture();
      await image.saveTo(outputPath);
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.ready,
        statusMessage: 'Photo captured successfully.',
        activeDevice: _snapshot.activeDevice,
      ));
      return outputPath;
    } on CameraException catch (error) {
      _setSnapshot(CameraHealthSnapshot(
        status: CameraConnectionStatus.error,
        statusMessage: _friendlyCameraError(error),
        activeDevice: _snapshot.activeDevice,
      ));
      rethrow;
    }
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
    if (controller != null) await controller.dispose();
    await _statusController.close();
  }
}
