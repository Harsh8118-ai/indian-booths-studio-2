enum CameraCategory { builtInFront, builtInRear, externalDslr, unknown }

enum CameraConnectionStatus {
  unconfigured,
  disconnected,
  discovering,
  connecting,
  ready,
  capturing,
  error,
}

class CameraDeviceInfo {
  const CameraDeviceInfo({
    required this.id,
    required this.displayName,
    required this.category,
    this.manufacturer,
    this.supportsVideo = false,
  });

  final String id;
  final String displayName;
  final CameraCategory category;
  final String? manufacturer;
  final bool supportsVideo;
}

class CameraHealthSnapshot {
  const CameraHealthSnapshot({
    required this.status,
    required this.statusMessage,
    this.activeDevice,
  });

  final CameraConnectionStatus status;
  final String statusMessage;
  final CameraDeviceInfo? activeDevice;
}

/// Hardware-agnostic camera abstraction.
///
/// Built-in mobile cameras and external DSLR SDK bridges implement this contract.
abstract interface class CameraDriver {
  String get driverName;
  bool get isSupportedOnCurrentBuild;
  CameraHealthSnapshot get currentSnapshot;
  Stream<CameraHealthSnapshot> get statusStream;

  Future<List<CameraDeviceInfo>> discoverCameras();
  Future<void> connect(CameraDeviceInfo device);
  Future<void> disconnect();
  Future<String> capturePhoto({required String outputPath});
}
