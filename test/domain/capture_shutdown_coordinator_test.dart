import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:indian_booths_studio/domain/camera/camera_driver.dart';
import 'package:indian_booths_studio/domain/capture/capture_models.dart';
import 'package:indian_booths_studio/domain/capture/capture_shutdown_coordinator.dart';

class _RecordingDriver implements CameraDriver {
  final _controller = StreamController<CameraHealthSnapshot>.broadcast();
  final List<bool> disconnectAbortFlags = [];
  bool activeRecording = true;

  @override
  String get driverName => 'Test Driver';
  @override
  bool get isSupportedOnCurrentBuild => true;
  @override
  CameraCapabilities get capabilities => const CameraCapabilities();
  @override
  CameraHealthSnapshot get currentSnapshot => const CameraHealthSnapshot(
    status: CameraConnectionStatus.ready,
    statusMessage: 'Ready',
  );
  @override
  Stream<CameraHealthSnapshot> get statusStream => _controller.stream;
  @override
  Future<List<CameraDeviceInfo>> discoverCameras() async => const [];
  @override
  Future<void> connect(
    CameraDeviceInfo device, {
    CameraQualityPreset qualityPreset = CameraQualityPreset.veryHigh,
    bool enableAudio = false,
    bool fallbackWithoutAudio = false,
  }) async {}
  @override
  Future<void> disconnect({bool abortActiveRecording = false}) async {
    disconnectAbortFlags.add(abortActiveRecording);
    if (activeRecording && !abortActiveRecording) {
      throw CameraActiveRecordingException('Recording is still active.');
    }
  }

  @override
  Future<String> capturePhoto({required String outputPath}) async => outputPath;
  @override
  Future<void> startVideoRecording() async => activeRecording = true;
  @override
  Future<String> stopVideoRecording({required String outputPath}) async {
    activeRecording = false;
    return outputPath;
  }

  @override
  Future<void> setZoomLevel(double zoom) async {}
  @override
  Future<void> setFlashMode(StudioFlashMode mode) async {}
  @override
  Future<void> setExposureOffset(double offset) async {}
  @override
  Future<void> setFocusPoint({required double x, required double y}) async {}
  void dispose() => _controller.close();
}

void main() {
  test('finalises active recording before disconnecting and never passes abortActiveRecording: true', () async {
    final coordinator = CaptureShutdownCoordinator();
    final driver = _RecordingDriver();
    addTearDown(driver.dispose);

    final events = <String>[];
    final outcome = await coordinator.coordinateShutdown(
      isRecording: true,
      driver: driver,
      finalizeRecording: () async {
        events.add('finalize_start');
        await Future<void>.delayed(const Duration(milliseconds: 10));
        driver.activeRecording = false;
        events.add('finalize_done');
        return VideoRecordingOutcome.interruptedSaved;
      },
      onDisconnectBlocked: (diag) async => events.add('blocked:$diag'),
    );

    expect(outcome, VideoRecordingOutcome.interruptedSaved);
    expect(events, ['finalize_start', 'finalize_done']);
    expect(driver.disconnectAbortFlags, [false]);
  });

  test('deduplicates concurrent lifecycle pause and widget disposal without racing stop/disconnect', () async {
    final coordinator = CaptureShutdownCoordinator();
    final driver = _RecordingDriver();
    addTearDown(driver.dispose);

    var finalizeCalls = 0;
    final gate = Completer<void>();

    final first = coordinator.coordinateShutdown(
      isRecording: true,
      driver: driver,
      finalizeRecording: () async {
        finalizeCalls++;
        await gate.future;
        driver.activeRecording = false;
        return VideoRecordingOutcome.interruptedSaved;
      },
      onDisconnectBlocked: (_) async {},
    );
    final second = coordinator.coordinateShutdown(
      isRecording: true,
      driver: driver,
      finalizeRecording: () async {
        finalizeCalls++;
        return VideoRecordingOutcome.interruptedSaved;
      },
      onDisconnectBlocked: (_) async {},
    );

    gate.complete();
    final results = await Future.wait([first, second]);

    expect(finalizeCalls, 1);
    expect(driver.disconnectAbortFlags, [false]);
    expect(results, [
      VideoRecordingOutcome.interruptedSaved,
      VideoRecordingOutcome.interruptedSaved,
    ]);
  });

  test('refuses to abort recording when finalisation fails and reports unrecoverableFailed', () async {
    final coordinator = CaptureShutdownCoordinator();
    final driver = _RecordingDriver()..activeRecording = true;
    addTearDown(driver.dispose);

    String? diagnostic;
    final outcome = await coordinator.coordinateShutdown(
      isRecording: true,
      driver: driver,
      finalizeRecording: () async {
        return VideoRecordingOutcome.unrecoverableFailed;
      },
      onDisconnectBlocked: (diag) async => diagnostic = diag,
    );

    expect(outcome, VideoRecordingOutcome.unrecoverableFailed);
    expect(driver.disconnectAbortFlags, [false]);
    expect(driver.activeRecording, isTrue);
    expect(diagnostic, contains('Recording is still active'));
  });
}
