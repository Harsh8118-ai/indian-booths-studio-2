import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/domain/camera/camera_driver.dart';
import 'package:indian_booths_studio/domain/storage/storage_engine.dart';
import 'package:indian_booths_studio/hardware/camera/mobile_camera_driver.dart';

class _FakeStorageEngine implements StorageEngine {
  _FakeStorageEngine({this.report});

  StorageHealthReport? report;
  Object? error;

  @override
  Future<StorageHealthReport> checkStorageHealth() async {
    if (error != null) throw error!;
    return report ??
        const StorageHealthReport(
          availableBytes: 4 * 1024 * 1024 * 1024,
          usedByStudioBytes: 1024,
          isLowStorageWarning: false,
          isCriticalBlock: false,
          isCapacityVerified: true,
        );
  }

  @override
  Future<String> resolveEventWorkspacePath(String eventId) async =>
      '/tmp/events/$eventId';
}

class _FakeControllerHandle implements CameraControllerHandle {
  _FakeControllerHandle({
    this.preset,
    this.enableAudio = false,
    this.initError,
    this.startRecordingError,
    this.stopRecordingError,
  });

  final ResolutionPreset? preset;
  final bool enableAudio;
  final CameraException? initError;
  final CameraException? startRecordingError;
  final CameraException? stopRecordingError;
  final Size? preview = const Size(1920, 1080);

  bool _initialized = false;
  bool _takingPicture = false;
  bool _recordingVideo = false;
  bool disposed = false;
  Completer<void>? photoBlocker;
  int stopCalls = 0;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isTakingPicture => _takingPicture;

  @override
  bool get isRecordingVideo => _recordingVideo;

  @override
  Size? get previewSize => preview;

  @override
  CameraController? get nativeController => null;

  @override
  Future<void> initialize() async {
    if (initError != null) throw initError!;
    _initialized = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    _initialized = false;
  }

  @override
  Future<double> getMinZoomLevel() async => 1.0;

  @override
  Future<double> getMaxZoomLevel() async => 4.0;

  @override
  Future<double> getMinExposureOffset() async => -2.0;

  @override
  Future<double> getMaxExposureOffset() async => 2.0;

  @override
  Future<void> setZoomLevel(double zoom) async {}

  @override
  Future<void> setFlashMode(FlashMode mode) async {}

  @override
  Future<void> setExposureOffset(double offset) async {}

  @override
  Future<void> setFocusPoint(Offset point) async {}

  @override
  Future<void> setExposurePoint(Offset point) async {}

  @override
  Future<String> takePictureAndSave(String outputPath) async {
    _takingPicture = true;
    try {
      if (photoBlocker != null) {
        await photoBlocker!.future;
      }
      final file = File(outputPath);
      await file.writeAsBytes(const [0xFF, 0xD8, 0xFF, 0xD9]);
      return outputPath;
    } finally {
      _takingPicture = false;
    }
  }

  @override
  Future<void> startVideoRecording() async {
    if (startRecordingError != null) throw startRecordingError!;
    _recordingVideo = true;
  }

  @override
  Future<String> stopVideoRecordingAndSave(String outputPath) async {
    stopCalls++;
    if (stopRecordingError != null) throw stopRecordingError!;
    _recordingVideo = false;
    final file = File(outputPath);
    await file.writeAsBytes(const [0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]);
    return outputPath;
  }
}

class _FakeCameraBackend implements CameraPlatformBackend {
  _FakeCameraBackend({
    required this.cameras,
    Map<String, ProbedCameraHardware>? probed,
    this.controllerBuilder,
  }) : _probed = probed ?? const {};

  final List<CameraDescription> cameras;
  final Map<String, ProbedCameraHardware> _probed;
  final _FakeControllerHandle Function(
    CameraDescription description,
    ResolutionPreset preset,
    bool enableAudio,
  )?
  controllerBuilder;

  final List<_FakeControllerHandle> createdControllers = [];

  @override
  bool get isSupportedOnCurrentBuild => true;

  @override
  Future<List<CameraDescription>> listAvailableCameras() async => cameras;

  @override
  Future<ProbedCameraHardware> probeHardware(
    CameraDescription description,
  ) async {
    return _probed[description.name] ?? const ProbedCameraHardware();
  }

  @override
  CameraControllerHandle createController(
    CameraDescription description,
    ResolutionPreset preset, {
    required bool enableAudio,
  }) {
    final handle = controllerBuilder != null
        ? controllerBuilder!(description, preset, enableAudio)
        : _FakeControllerHandle(preset: preset, enableAudio: enableAudio);
    createdControllers.add(handle);
    return handle;
  }
}

const _rearCamera = CameraDescription(
  name: '0',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);

const _frontCamera = CameraDescription(
  name: '1',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
);

const _verifiedRearProbed = ProbedCameraHardware(
  verified: true,
  supportsPhoto: true,
  supportsVideo: true,
  supportsFlash: true,
  supportsTorch: false,
  torchVerified: false,
  supportsTapToFocus: true,
  supportsExposurePoint: true,
  supportsQualitySelection: true,
  maxPhotoShortEdgePx: 1080,
  maxVideoShortEdgePx: 1080,
  supportedPhotoShortEdges: [720, 1080],
  supportedVideoShortEdges: [720, 1080],
);

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ibs_cam_driver_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('reports unverified capabilities honestly as false instead of guessing from lens direction', () async {
    final backend = _FakeCameraBackend(
      cameras: const [_rearCamera],
      // Empty probed map simulates unavailable Camera2 probing.
    );
    final driver = MobileCameraDriver(
      backend: backend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(driver.dispose);

    final devices = await driver.discoverCameras();
    expect(devices, hasLength(1));
    expect(devices.single.supportsVideo, isFalse);

    await driver.connect(devices.single);
    final caps = driver.capabilities;
    expect(caps.capabilitiesVerified, isFalse);
    expect(caps.supportsFlash, isFalse);
    expect(caps.supportsTorch, isFalse);
    expect(caps.supportsTapToFocus, isFalse);
    expect(caps.supportsVideo, isFalse);
    expect(caps.supportsQualitySelection, isFalse);
    expect(driver.currentSnapshot.warningMessage, isNotNull);
  });

  test(
    'falls back to supported resolution preset when 4K is unavailable',
    () async {
      final backend = _FakeCameraBackend(
        cameras: const [_rearCamera],
        probed: const {'0': _verifiedRearProbed},
      );
      final driver = MobileCameraDriver(
        backend: backend,
        storageEngine: _FakeStorageEngine(),
      );
      addTearDown(driver.dispose);

      final devices = await driver.discoverCameras();
      await driver.connect(
        devices.single,
        qualityPreset: CameraQualityPreset.veryHigh,
      );

      expect(
        driver.currentSnapshot.requestedQualityPreset,
        CameraQualityPreset.veryHigh,
      );
      expect(driver.currentSnapshot.qualityPreset, CameraQualityPreset.high);
      expect(
        driver.capabilities.supportedPresets,
        containsAll([
          CameraQualityPreset.standard,
          CameraQualityPreset.high,
          CameraQualityPreset.max,
        ]),
      );
      expect(driver.currentSnapshot.warningMessage, contains('unavailable'));
    },
  );

  test('handles microphone permission denial explicitly and supports audio-off fallback', () async {
    final backend = _FakeCameraBackend(
      cameras: const [_rearCamera],
      probed: const {'0': _verifiedRearProbed},
      controllerBuilder: (_, preset, enableAudio) => _FakeControllerHandle(
        preset: preset,
        enableAudio: enableAudio,
        initError: enableAudio
            ? CameraException('AudioAccessDenied', 'Mic denied')
            : null,
      ),
    );
    final driver = MobileCameraDriver(
      backend: backend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(driver.dispose);

    final devices = await driver.discoverCameras();
    await expectLater(
      driver.connect(
        devices.single,
        enableAudio: true,
        fallbackWithoutAudio: false,
      ),
      throwsA(
        isA<CameraPermissionDeniedException>().having(
          (e) => e.isAudio,
          'isAudio',
          isTrue,
        ),
      ),
    );
    expect(driver.currentSnapshot.audioPermissionDenied, isTrue);
    expect(driver.currentSnapshot.isAudioEnabled, isFalse);

    await driver.connect(
      devices.single,
      enableAudio: true,
      fallbackWithoutAudio: true,
    );
    expect(driver.currentSnapshot.status, CameraConnectionStatus.ready);
    expect(driver.currentSnapshot.isAudioEnabled, isFalse);
    expect(driver.currentSnapshot.audioPermissionDenied, isTrue);
    expect(driver.currentSnapshot.warningMessage, contains('without audio'));
  });

  test('enforces strict photo/video mutual exclusion and blocks disconnect/reconnect during recording', () async {
    final backend = _FakeCameraBackend(
      cameras: const [_rearCamera, _frontCamera],
      probed: const {'0': _verifiedRearProbed, '1': _verifiedRearProbed},
    );
    final driver = MobileCameraDriver(
      backend: backend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(driver.dispose);

    final devices = await driver.discoverCameras();
    await driver.connect(
      devices.first,
      qualityPreset: CameraQualityPreset.high,
    );

    await driver.startVideoRecording();
    expect(driver.isRecordingVideo, isTrue);

    // Cannot take photo while recording video.
    await expectLater(
      driver.capturePhoto(outputPath: '${tempDir.path}/still.jpg'),
      throwsA(isA<CameraActiveRecordingException>()),
    );

    // Cannot start a second recording while recording.
    await expectLater(
      driver.startVideoRecording(),
      throwsA(isA<CameraActiveRecordingException>()),
    );

    // Cannot disconnect silently while recording.
    await expectLater(
      driver.disconnect(),
      throwsA(isA<CameraActiveRecordingException>()),
    );

    // Cannot reconnect / switch camera while recording.
    await expectLater(
      driver.connect(devices.last, qualityPreset: CameraQualityPreset.high),
      throwsA(isA<CameraActiveRecordingException>()),
    );

    // Stopping succeeds and restores ready state.
    final videoPath = '${tempDir.path}/clip.mp4';
    await driver.stopVideoRecording(outputPath: videoPath);
    expect(driver.isRecordingVideo, isFalse);
    expect(File(videoPath).existsSync(), isTrue);
    expect(driver.currentSnapshot.status, CameraConnectionStatus.ready);

    // Switching camera now succeeds.
    await driver.connect(devices.last, qualityPreset: CameraQualityPreset.high);
    expect(driver.currentSnapshot.activeDevice?.id, '1');
  });

  test(
    'rejects starting video recording while a photo capture is in progress',
    () async {
      final photoBlocker = Completer<void>();
      final backend = _FakeCameraBackend(
        cameras: const [_rearCamera],
        probed: const {'0': _verifiedRearProbed},
        controllerBuilder: (_, preset, enableAudio) =>
            _FakeControllerHandle(preset: preset, enableAudio: enableAudio)
              ..photoBlocker = photoBlocker,
      );
      final driver = MobileCameraDriver(
        backend: backend,
        storageEngine: _FakeStorageEngine(),
      );
      addTearDown(driver.dispose);

      final devices = await driver.discoverCameras();
      await driver.connect(
        devices.single,
        qualityPreset: CameraQualityPreset.high,
      );

      final photoFuture = driver.capturePhoto(
        outputPath: '${tempDir.path}/slow.jpg',
      );
      await Future<void>.delayed(Duration.zero);

      await expectLater(
        driver.startVideoRecording(),
        throwsA(isA<CameraBusyException>()),
      );
      await expectLater(
        driver.capturePhoto(outputPath: '${tempDir.path}/dup.jpg'),
        throwsA(isA<CameraBusyException>()),
      );

      photoBlocker.complete();
      await photoFuture;
      expect(driver.isCapturingPhoto, isFalse);
    },
  );

  test(
    'blocks video recording when storage is insufficient or health check fails',
    () async {
      final backend = _FakeCameraBackend(
        cameras: const [_rearCamera],
        probed: const {'0': _verifiedRearProbed},
      );
      final storage = _FakeStorageEngine(
        report: const StorageHealthReport(
          availableBytes: 100 * 1024 * 1024,
          usedByStudioBytes: 1024,
          isLowStorageWarning: true,
          isCriticalBlock: true,
          isCapacityVerified: true,
        ),
      );
      final driver = MobileCameraDriver(
        backend: backend,
        storageEngine: storage,
      );
      addTearDown(driver.dispose);

      final devices = await driver.discoverCameras();
      await driver.connect(
        devices.single,
        qualityPreset: CameraQualityPreset.high,
      );

      await expectLater(
        driver.startVideoRecording(),
        throwsA(isA<CameraRecordingStorageException>()),
      );
      expect(driver.isRecordingVideo, isFalse);

      storage.report = null;
      storage.error = const FileSystemException('StatFs failed');
      await expectLater(
        driver.startVideoRecording(),
        throwsA(isA<CameraRecordingStorageException>()),
      );
      expect(driver.isRecordingVideo, isFalse);
    },
  );

  test('recovers cleanly when start or stop recording fails', () async {
    final startFailBackend = _FakeCameraBackend(
      cameras: const [_rearCamera],
      probed: const {'0': _verifiedRearProbed},
      controllerBuilder: (_, preset, enableAudio) => _FakeControllerHandle(
        preset: preset,
        enableAudio: enableAudio,
        startRecordingError: CameraException('CameraError', 'Recorder busy'),
      ),
    );
    final startFailDriver = MobileCameraDriver(
      backend: startFailBackend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(startFailDriver.dispose);

    final startDevices = await startFailDriver.discoverCameras();
    await startFailDriver.connect(
      startDevices.single,
      qualityPreset: CameraQualityPreset.high,
    );
    await expectLater(
      startFailDriver.startVideoRecording(),
      throwsA(isA<CameraException>()),
    );
    expect(startFailDriver.isRecordingVideo, isFalse);
    expect(startFailDriver.isBusy, isFalse);
    expect(
      startFailDriver.currentSnapshot.status,
      CameraConnectionStatus.error,
    );

    final backend = _FakeCameraBackend(
      cameras: const [_rearCamera],
      probed: const {'0': _verifiedRearProbed},
      controllerBuilder: (_, preset, enableAudio) => _FakeControllerHandle(
        preset: preset,
        enableAudio: enableAudio,
        stopRecordingError: CameraException('CameraError', 'Muxer failed'),
      ),
    );
    final driver = MobileCameraDriver(
      backend: backend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(driver.dispose);

    final devices = await driver.discoverCameras();
    await driver.connect(
      devices.single,
      qualityPreset: CameraQualityPreset.high,
    );

    await driver.startVideoRecording();
    expect(driver.isRecordingVideo, isTrue);

    await expectLater(
      driver.stopVideoRecording(outputPath: '${tempDir.path}/broken.mp4'),
      throwsA(isA<CameraException>()),
    );
    // If the underlying controller still reports an active recording after a
    // failed stop, the driver honestly keeps protecting it until forced reset.
    expect(driver.isRecordingVideo, isTrue);
    expect(driver.isBusy, isFalse);
    expect(driver.currentSnapshot.status, CameraConnectionStatus.error);
    expect(
      driver.currentSnapshot.statusMessage,
      contains('could not be finalized'),
    );

    // Driver accepts a forced disconnect after recording error without deadlock.
    await driver.disconnect(abortActiveRecording: true);
    expect(driver.isRecordingVideo, isFalse);
    expect(driver.currentSnapshot.status, CameraConnectionStatus.disconnected);
  });

  test('does not infer torch support from flash availability and stays conservative on resolution tiers', () async {
    const probed = ProbedCameraHardware(
      verified: true,
      supportsPhoto: true,
      supportsVideo: true,
      supportsFlash: true,
      // Simulates FLASH_INFO_AVAILABLE=true without independent torch proof.
      supportsTorch: true,
      torchVerified: false,
      supportsTapToFocus: true,
      supportsExposurePoint: true,
      supportsQualitySelection: true,
      maxPhotoShortEdgePx: 2160,
      maxVideoShortEdgePx: 2160,
      // Deliberately omits 1080 to confirm no intermediate tier is guessed.
      supportedPhotoShortEdges: [720, 2160],
      supportedVideoShortEdges: [720, 2160],
    );
    final backend = _FakeCameraBackend(
      cameras: const [_rearCamera],
      probed: const {'0': probed},
    );
    final driver = MobileCameraDriver(
      backend: backend,
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(driver.dispose);

    final devices = await driver.discoverCameras();
    await driver.connect(
      devices.single,
      qualityPreset: CameraQualityPreset.high,
    );

    expect(driver.capabilities.supportsFlash, isTrue);
    expect(driver.capabilities.torchVerified, isFalse);
    expect(driver.capabilities.supportsTorch, isFalse);
    expect(driver.capabilities.runtimeTested, isFalse);
    expect(
      driver.capabilities.supportedPresets,
      equals([
        CameraQualityPreset.standard,
        CameraQualityPreset.veryHigh,
        CameraQualityPreset.max,
      ]),
    );
    expect(
      driver.currentSnapshot.warningMessage,
      contains('not been runtime-tested'),
    );

    // Without explicit short-edge lists, max edge alone must not invent tiers.
    const maxOnly = ProbedCameraHardware(
      verified: true,
      supportsPhoto: true,
      supportsVideo: true,
      maxPhotoShortEdgePx: 2160,
      maxVideoShortEdgePx: 2160,
      supportsQualitySelection: true,
    );
    final maxOnlyDriver = MobileCameraDriver(
      backend: _FakeCameraBackend(
        cameras: const [_rearCamera],
        probed: const {'0': maxOnly},
      ),
      storageEngine: _FakeStorageEngine(),
    );
    addTearDown(maxOnlyDriver.dispose);

    final d2 = await maxOnlyDriver.discoverCameras();
    await maxOnlyDriver.connect(d2.single);
    expect(maxOnlyDriver.capabilities.supportedPresets, isEmpty);
    expect(maxOnlyDriver.capabilities.supportsQualitySelection, isFalse);
  });
}
