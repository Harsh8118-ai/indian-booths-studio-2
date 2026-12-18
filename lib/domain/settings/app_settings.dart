import '../events/event_models.dart';

/// Typed application-wide configuration independent of individual events.
class AppSettings {
  const AppSettings({
    this.boothName = 'Booth Station 01',
    this.defaultPrintFormat = PrintFormat.standard4x6,
    this.defaultApprovalMode = PrintApprovalMode.guest,
    this.guestRetakeAllowed = true,
    this.guestShowQrScreen = true,
    this.localSharePort = 8742,
    this.lowStorageWarningMb = 2048,
    this.criticalStorageBlockMb = 512,
    this.slideshowIntervalSeconds = 5,
    this.slideshowShowEventBranding = true,
    this.autoRecoverInterruptedSessions = true,
  });

  final String boothName;
  final PrintFormat defaultPrintFormat;
  final PrintApprovalMode defaultApprovalMode;
  final bool guestRetakeAllowed;
  final bool guestShowQrScreen;
  final int localSharePort;
  final int lowStorageWarningMb;
  final int criticalStorageBlockMb;
  final int slideshowIntervalSeconds;
  final bool slideshowShowEventBranding;
  final bool autoRecoverInterruptedSessions;

  AppSettings copyWith({
    String? boothName,
    PrintFormat? defaultPrintFormat,
    PrintApprovalMode? defaultApprovalMode,
    bool? guestRetakeAllowed,
    bool? guestShowQrScreen,
    int? localSharePort,
    int? lowStorageWarningMb,
    int? criticalStorageBlockMb,
    int? slideshowIntervalSeconds,
    bool? slideshowShowEventBranding,
    bool? autoRecoverInterruptedSessions,
  }) {
    return AppSettings(
      boothName: boothName ?? this.boothName,
      defaultPrintFormat: defaultPrintFormat ?? this.defaultPrintFormat,
      defaultApprovalMode: defaultApprovalMode ?? this.defaultApprovalMode,
      guestRetakeAllowed: guestRetakeAllowed ?? this.guestRetakeAllowed,
      guestShowQrScreen: guestShowQrScreen ?? this.guestShowQrScreen,
      localSharePort: localSharePort ?? this.localSharePort,
      lowStorageWarningMb: lowStorageWarningMb ?? this.lowStorageWarningMb,
      criticalStorageBlockMb:
          criticalStorageBlockMb ?? this.criticalStorageBlockMb,
      slideshowIntervalSeconds:
          slideshowIntervalSeconds ?? this.slideshowIntervalSeconds,
      slideshowShowEventBranding:
          slideshowShowEventBranding ?? this.slideshowShowEventBranding,
      autoRecoverInterruptedSessions:
          autoRecoverInterruptedSessions ?? this.autoRecoverInterruptedSessions,
    );
  }
}

abstract interface class SettingsRepository {
  Future<AppSettings> loadSettings();
  Future<void> saveSettings(AppSettings settings);
}
