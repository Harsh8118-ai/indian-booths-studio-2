enum CameraCategory { builtInFront, builtInRear, externalDslr, unknown }

enum CameraConnectionStatus {
  unconfigured,
  disconnected,
  discovering,
  connecting,
  ready,
  capturing,
  recording,
  error,
}

enum StudioFlashMode { off, auto, always, torch }

enum CameraQualityPreset {
  standard('Standard (720p)'),
  high('High (1080p)'),
  veryHigh('Very High (4K / Max)'),
  max('Maximum Sensor');

  const CameraQualityPreset(this.label);
  final String label;
}

/// Hardware capabilities exposed honestly by the active camera adapter.
/// UI controls must consult this before showing zoom, flash, exposure, or video.
class CameraCapabilities {
  const CameraCapabilities({
    this.supportsPhoto = false,
    this.supportsVideo = false,
    this.supportsZoom = false,
    this.minZoom = 1.0,
    this.maxZoom = 1.0,
    this.supportsFlash = false,
    this.supportsTorch = false,
    this.supportsExposure = false,
    this.minExposureOffset = 0.0,
    this.maxExposureOffset = 0.0,
    this.supportsTapToFocus = false,
    this.supportsQualitySelection = false,
  });

  final bool supportsPhoto;
  final bool supportsVideo;
  final bool supportsZoom;
  final double minZoom;
  final double maxZoom;
  final bool supportsFlash;
  final bool supportsTorch;
  final bool supportsExposure;
  final double minExposureOffset;
  final double maxExposureOffset;
  final bool supportsTapToFocus;
  final bool supportsQualitySelection;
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
    this.capabilities = const CameraCapabilities(),
    this.currentZoom = 1.0,
    this.flashMode = StudioFlashMode.off,
    this.exposureOffset = 0.0,
    this.qualityPreset = CameraQualityPreset.veryHigh,
    this.isRecording = false,
  });

  final CameraConnectionStatus status;
  final String statusMessage;
  final CameraDeviceInfo? activeDevice;
  final CameraCapabilities capabilities;
  final double currentZoom;
  final StudioFlashMode flashMode;
  final double exposureOffset;
  final CameraQualityPreset qualityPreset;
  final bool isRecording;
}

/// Hardware-agnostic camera abstraction.
///
/// Built-in mobile cameras and future external DSLR SDK bridges implement this
/// contract. Both photo and video workflows are first-class citizens.
abstract interface class CameraDriver {
  String get driverName;
  bool get isSupportedOnCurrentBuild;
  CameraCapabilities get capabilities;
  CameraHealthSnapshot get currentSnapshot;
  Stream<CameraHealthSnapshot> get statusStream;

  Future<List<CameraDeviceInfo>> discoverCameras();
  Future<void> connect(
    CameraDeviceInfo device, {
    CameraQualityPreset qualityPreset = CameraQualityPreset.veryHigh,
    bool enableAudio = false,
  });
  Future<void> disconnect();

  // Photo workflow
  Future<String> capturePhoto({required String outputPath});

  // Video workflow
  Future<void> startVideoRecording();
  Future<String> stopVideoRecording({required String outputPath});

  // Hardware controls (gated by [capabilities])
  Future<void> setZoomLevel(double zoom);
  Future<void> setFlashMode(StudioFlashMode mode);
  Future<void> setExposureOffset(double offset);
  Future<void> setFocusPoint({required double x, required double y});
}
