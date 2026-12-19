import 'dart:async';

import '../camera/camera_driver.dart';
import 'capture_models.dart';

/// Coordinates camera finalisation and disconnection across widget disposal and
/// app lifecycle pause events so they never race or silently abort an active
/// video recording.
///
/// Crucially:
/// - Never calls `disconnect(abortActiveRecording: true)` automatically.
/// - Deduplicates concurrent pause/dispose invocations into a single future.
/// - Only disconnects the driver after an active recording is cleanly finalised
///   (or when no recording is active). If finalisation fails and the recorder
///   still reports active, leaves the driver protected and marks the session
///   interrupted with diagnostics.
class CaptureShutdownCoordinator {
  Future<VideoRecordingOutcome?>? _inFlight;

  bool get isShuttingDown => _inFlight != null;

  Future<VideoRecordingOutcome?> coordinateShutdown({
    required bool isRecording,
    required CameraDriver driver,
    required Future<VideoRecordingOutcome> Function() finalizeRecording,
    required Future<void> Function(String diagnostic) onDisconnectBlocked,
  }) {
    final existing = _inFlight;
    if (existing != null) {
      return existing;
    }

    final future = () async {
      VideoRecordingOutcome? outcome;
      if (isRecording) {
        outcome = await finalizeRecording();
      }
      try {
        // Never abort an active recording implicitly on pause or dispose.
        await driver.disconnect(abortActiveRecording: false);
      } catch (error) {
        await onDisconnectBlocked(error.toString());
        if (isRecording && outcome != VideoRecordingOutcome.interruptedSaved) {
          outcome = VideoRecordingOutcome.unrecoverableFailed;
        }
      }
      return outcome;
    }();

    _inFlight = future;
    future.whenComplete(() {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    });
    return future;
  }
}
