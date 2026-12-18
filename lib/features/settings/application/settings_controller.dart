import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers/studio_providers.dart';
import '../../../domain/settings/app_settings.dart';

class SettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    return ref.read(settingsRepositoryProvider).loadSettings();
  }

  Future<void> updateSettings(AppSettings updated) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref.read(settingsRepositoryProvider).saveSettings(updated);
      ref.read(studioLoggerProvider).info(
            'Settings',
            'Updated application settings for "${updated.boothName}".',
          );
      return updated;
    });
  }
}

final settingsControllerProvider =
    AsyncNotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);
