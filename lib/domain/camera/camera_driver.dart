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

/// Requested quality target tiers for Flutter's camera backend.
/// These are requests only — not guaranteed output resolutions. Always verify
/// actual captured dimensions from the saved media file.
enum CameraQualityPreset {
  standard('720p target', 720),
  high('1080p target', 1080),
  veryHigh('4K target', 2160),
  max('Sensor max', 0);

  const CameraQualityPreset(this.label, this.targetShortEdgePx);
  final String label;
  final int targetShortEdgePx;
}

class CameraBusyException extends StateError {
  CameraBusyException(super.message);
}

class CameraActiveRecordingException extends StateError {
  CameraActiveRecordingException(super.message);
}

class CameraRecordingStorageException extends StateError {
  CameraRecordingStorageException(super.message);
}

class CameraPermissionDeniedException implements Exception {
  const CameraPermissionDeniedException({
    required this.message,
    this.isAudio = false,
  });

  final String message;
  final bool isAudio;

  @override
  String toString() => message;
}

/// Hardware capabilities exposed honestly by the active camera adapter.
/// UI controls must consult this before showing zoom, flash, exposure, or video.
/// Unverified capabilities default to `false` rather than being guessed.
/// Probed metadata does NOT guarantee runtime compatibility until physically
/// tested ([runtimeTested]).
class CameraCapabilities {
  const CameraCapabilities({
    this.capabilitiesVerified = false,
    this.runtimeTested = false,
    this.torchVerified = false,
    this.supportsPhoto = false,
    this.supportsVideo = false,
    this.supportsZoom = false,
    this.minZoom = 1.0,
    this.maxZoom = 1.0,
    this.supportsFlash = false,
    this.supportsTorch = false,
    this.supportsExposure = false,
    this.supportsExposurePoint = false,
    this.minExposureOffset = 0.0,
    this.maxExposureOffset = 0.0,
    this.supportsTapToFocus = false,
    this.supportsQualitySelection = false,
    this.supportedPresets = const <CameraQualityPreset>[],
    this.maxPhotoShortEdgePx,
    this.maxVideoShortEdgePx,
  });

  /// Whether hardware metadata was read from the platform camera API.
  final bool capabilitiesVerified;

  /// Whether capabilities have been physically exercised and confirmed at runtime.
  final bool runtimeTested;

  /// Whether continuous torch mode has been independently verified (never inferred
  /// solely from `FLASH_INFO_AVAILABLE`).
  final bool torchVerified;
  final bool supportsPhoto;
  final bool supportsVideo;
  final bool supportsZoom;
  final double minZoom;
  final double maxZoom;
  final bool supportsFlash;
  final bool supportsTorch;
  final bool supportsExposure;
  final bool supportsExposurePoint;
  final double minExposureOffset;
  final double maxExposureOffset;
  final bool supportsTapToFocus;
  final bool supportsQualitySelection;
  final List<CameraQualityPreset> supportedPresets;
  final int? maxPhotoShortEdgePx;
  final int? maxVideoShortEdgePx;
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
    this.requestedQualityPreset,
    this.previewWidthPx,
    this.previewHeightPx,
    this.isRecording = false,
    this.isAudioEnabled = false,
    this.audioPermissionDenied = false,
    this.warningMessage,
  });

  final CameraConnectionStatus status;
  final String statusMessage;
  final CameraDeviceInfo? activeDevice;
  final CameraCapabilities capabilities;
  final double currentZoom;
  final StudioFlashMode flashMode;
  final double exposureOffset;
  final CameraQualityPreset qualityPreset;
  final CameraQualityPreset? requestedQualityPreset;
  final int? previewWidthPx;
  final int? previewHeightPx;
  final bool isRecording;
  final bool isAudioEnabled;
  final bool audioPermissionDenied;
  final String? warningMessage;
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
    bool fallbackWithoutAudio = false,
  });

  /// Disconnects the camera. Implementations must refuse to silently discard
  /// an active video recording unless [abortActiveRecording] is `true`.
  Future<void> disconnect({bool abortActiveRecording = false});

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
