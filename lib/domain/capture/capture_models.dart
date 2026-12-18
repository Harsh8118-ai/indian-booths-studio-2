enum SessionType { photo, video }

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
