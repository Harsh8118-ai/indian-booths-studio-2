enum EventType {
  wedding('Wedding'),
  corporate('Corporate'),
  party('Party'),
  exhibition('Exhibition'),
  custom('Custom');

  const EventType(this.label);
  final String label;
}

enum EventStatus {
  draft('Draft'),
  active('Active'),
  paused('Paused'),
  archived('Archived');

  const EventStatus(this.label);
  final String label;
}

enum ExperienceMode {
  standard('Standard Photo Booth'),
  strip('Strip Photo Booth'),
  magazine('Magazine Photo Booth'),
  vintage('Vintage Photo Booth'),
  mirror('Mirror Selfie Booth'),
  video('Video Booth');

  const ExperienceMode(this.label);
  final String label;
}

enum PrintFormat {
  standard4x6('Standard 4×6"', 1200, 1800),
  strip2x6('Photo Strip 2×6"', 600, 1800);

  const PrintFormat(this.label, this.widthPx, this.heightPx);
  final String label;
  final int widthPx;
  final int heightPx;
}

enum PrintApprovalMode {
  guest('Guest Approval'),
  operator('Operator Approval');

  const PrintApprovalMode(this.label);
  final String label;
}

class EventSettings {
  const EventSettings({
    this.experienceMode = ExperienceMode.standard,
    this.photosPerSession = 4,
    this.countdownSeconds = 3,
    this.interShotDelaySeconds = 2,
    this.allowRetakes = true,
    this.maxRetakes = 2,
    this.videoDurationSeconds = 15,
    this.printFormat = PrintFormat.standard4x6,
    this.defaultPrintCopies = 1,
    this.printApprovalMode = PrintApprovalMode.guest,
    this.slideshowEnabled = true,
    this.slideshowIntervalSeconds = 5,
    this.qrSharingEnabled = true,
    this.qrExpiryMinutes = 120,
  });

  final ExperienceMode experienceMode;
  final int photosPerSession;
  final int countdownSeconds;
  final int interShotDelaySeconds;
  final bool allowRetakes;
  final int maxRetakes;
  final int videoDurationSeconds;
  final PrintFormat printFormat;
  final int defaultPrintCopies;
  final PrintApprovalMode printApprovalMode;
  final bool slideshowEnabled;
  final int slideshowIntervalSeconds;
  final bool qrSharingEnabled;
  final int qrExpiryMinutes;

  EventSettings copyWith({
    ExperienceMode? experienceMode,
    int? photosPerSession,
    int? countdownSeconds,
    int? interShotDelaySeconds,
    bool? allowRetakes,
    int? maxRetakes,
    int? videoDurationSeconds,
    PrintFormat? printFormat,
    int? defaultPrintCopies,
    PrintApprovalMode? printApprovalMode,
    bool? slideshowEnabled,
    int? slideshowIntervalSeconds,
    bool? qrSharingEnabled,
    int? qrExpiryMinutes,
  }) {
    return EventSettings(
      experienceMode: experienceMode ?? this.experienceMode,
      photosPerSession: photosPerSession ?? this.photosPerSession,
      countdownSeconds: countdownSeconds ?? this.countdownSeconds,
      interShotDelaySeconds:
          interShotDelaySeconds ?? this.interShotDelaySeconds,
      allowRetakes: allowRetakes ?? this.allowRetakes,
      maxRetakes: maxRetakes ?? this.maxRetakes,
      videoDurationSeconds: videoDurationSeconds ?? this.videoDurationSeconds,
      printFormat: printFormat ?? this.printFormat,
      defaultPrintCopies: defaultPrintCopies ?? this.defaultPrintCopies,
      printApprovalMode: printApprovalMode ?? this.printApprovalMode,
      slideshowEnabled: slideshowEnabled ?? this.slideshowEnabled,
      slideshowIntervalSeconds:
          slideshowIntervalSeconds ?? this.slideshowIntervalSeconds,
      qrSharingEnabled: qrSharingEnabled ?? this.qrSharingEnabled,
      qrExpiryMinutes: qrExpiryMinutes ?? this.qrExpiryMinutes,
    );
  }
}

class EventStatistics {
  const EventStatistics({
    this.totalSessions = 0,
    this.totalPhotos = 0,
    this.totalVideos = 0,
    this.completedPrintJobs = 0,
    this.failedPrintJobs = 0,
  });

  final int totalSessions;
  final int totalPhotos;
  final int totalVideos;
  final int completedPrintJobs;
  final int failedPrintJobs;
}

class StudioEvent {
  const StudioEvent({
    required this.id,
    required this.name,
    required this.eventType,
    required this.eventDate,
    required this.workspaceRelativePath,
    required this.status,
    required this.settings,
    required this.createdAt,
    required this.updatedAt,
    this.statistics = const EventStatistics(),
  });

  final String id;
  final String name;
  final EventType eventType;
  final DateTime eventDate;
  final String workspaceRelativePath;
  final EventStatus status;
  final EventSettings settings;
  final DateTime createdAt;
  final DateTime updatedAt;
  final EventStatistics statistics;

  StudioEvent copyWith({
    String? name,
    EventType? eventType,
    DateTime? eventDate,
    EventStatus? status,
    EventSettings? settings,
    DateTime? updatedAt,
    EventStatistics? statistics,
  }) {
    return StudioEvent(
      id: id,
      name: name ?? this.name,
      eventType: eventType ?? this.eventType,
      eventDate: eventDate ?? this.eventDate,
      workspaceRelativePath: workspaceRelativePath,
      status: status ?? this.status,
      settings: settings ?? this.settings,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      statistics: statistics ?? this.statistics,
    );
  }
}
