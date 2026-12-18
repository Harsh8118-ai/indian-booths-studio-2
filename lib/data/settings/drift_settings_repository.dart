import 'dart:convert';

import '../../domain/events/event_models.dart';
import '../../domain/settings/app_settings.dart';
import '../database/studio_database.dart';

/// SQLite-backed persistent application settings repository.
class DriftSettingsRepository implements SettingsRepository {
  DriftSettingsRepository({required StudioDatabase database}) : _db = database;

  static const String _settingsKey = 'app_settings_v1';
  final StudioDatabase _db;

  @override
  Future<AppSettings> loadSettings() async {
    final row = await (_db.select(_db.applicationSettingsTable)
          ..where((t) => t.key.equals(_settingsKey)))
        .getSingleOrNull();
    if (row == null) return const AppSettings();

    final decoded = jsonDecode(row.valueJson);
    if (decoded is! Map<String, dynamic>) return const AppSettings();

    return AppSettings(
      boothName: decoded['boothName'] as String? ?? 'Booth Station 01',
      defaultPrintFormat: _parseEnum(
        PrintFormat.values,
        decoded['defaultPrintFormat'] as String?,
        PrintFormat.standard4x6,
      ),
      defaultApprovalMode: _parseEnum(
        PrintApprovalMode.values,
        decoded['defaultApprovalMode'] as String?,
        PrintApprovalMode.guest,
      ),
      guestRetakeAllowed: decoded['guestRetakeAllowed'] as bool? ?? true,
      guestShowQrScreen: decoded['guestShowQrScreen'] as bool? ?? true,
      localSharePort: decoded['localSharePort'] as int? ?? 8742,
      lowStorageWarningMb: decoded['lowStorageWarningMb'] as int? ?? 2048,
      criticalStorageBlockMb: decoded['criticalStorageBlockMb'] as int? ?? 512,
      slideshowIntervalSeconds:
          decoded['slideshowIntervalSeconds'] as int? ?? 5,
      slideshowShowEventBranding:
          decoded['slideshowShowEventBranding'] as bool? ?? true,
      autoRecoverInterruptedSessions:
          decoded['autoRecoverInterruptedSessions'] as bool? ?? true,
    );
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    final payload = jsonEncode(<String, Object?>{
      'boothName': settings.boothName,
      'defaultPrintFormat': settings.defaultPrintFormat.name,
      'defaultApprovalMode': settings.defaultApprovalMode.name,
      'guestRetakeAllowed': settings.guestRetakeAllowed,
      'guestShowQrScreen': settings.guestShowQrScreen,
      'localSharePort': settings.localSharePort,
      'lowStorageWarningMb': settings.lowStorageWarningMb,
      'criticalStorageBlockMb': settings.criticalStorageBlockMb,
      'slideshowIntervalSeconds': settings.slideshowIntervalSeconds,
      'slideshowShowEventBranding': settings.slideshowShowEventBranding,
      'autoRecoverInterruptedSessions': settings.autoRecoverInterruptedSessions,
    });

    await _db.into(_db.applicationSettingsTable).insertOnConflictUpdate(
          ApplicationSettingsTableCompanion.insert(
            key: _settingsKey,
            valueJson: payload,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  T _parseEnum<T extends Enum>(List<T> values, String? name, T fallback) {
    if (name == null) return fallback;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return fallback;
  }
}
