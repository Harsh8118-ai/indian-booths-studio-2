enum SessionType { photo, video }

/// Honest outcome of a video recording attempt.
enum VideoRecordingOutcome {
  finalized('Finalised'),
  interruptedSaved('Interrupted — clip saved'),
  unrecoverableFailed('Failed — clip not saved');

  const VideoRecordingOutcome(this.label);
  final String label;
}

/// Snapshot of an interrupted video session for operator recovery/review.
/// Strictly scoped to the owning event and separate from photo-template recovery.
class VideoRecoveryRecord {
  const VideoRecoveryRecord({
    required this.sessionId,
    required this.eventId,
    required this.state,
    required this.startedAt,
    required this.hasSavedClip,
    required this.integrityValid,
    this.clipRelativePath,
    this.clipAbsolutePath,
    this.byteSize = 0,
    this.sha256Checksum,
    this.widthPx = 0,
    this.heightPx = 0,
    this.mediaIssue,
  });

  final String sessionId;
  final String eventId;
  final String state;
  final DateTime startedAt;
  final bool hasSavedClip;
  final bool integrityValid;
  final String? clipRelativePath;
  final String? clipAbsolutePath;
  final int byteSize;
  final String? sha256Checksum;
  final int widthPx;
  final int heightPx;
  final String? mediaIssue;

  bool get canApprove => hasSavedClip && integrityValid && mediaIssue == null;

  VideoRecordingOutcome get outcome => canApprove
      ? VideoRecordingOutcome.interruptedSaved
      : VideoRecordingOutcome.unrecoverableFailed;
}

enum CaptureSessionState {
  started,
  capturing,
  reviewing,
  composing,
  awaitingPrint,
  completed,
  interrupted,
  abandoned,
}

class CaptureSession {
  const CaptureSession({
    required this.id,
    required this.eventId,
    required this.sessionType,
    required this.targetShotCount,
    required this.state,
    required this.startedAt,
    this.templateId,
    this.completedAt,
    this.recoveredFromCrash = false,
  });

  final String id;
  final String eventId;
  final SessionType sessionType;
  final int targetShotCount;
  final CaptureSessionState state;
  final DateTime startedAt;
  final String? templateId;
  final DateTime? completedAt;
  final bool recoveredFromCrash;
}
