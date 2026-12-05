import 'settings_models.dart';

abstract interface class SettingsRepository {
  Future<SettingsData> fetchSettings();

  Future<void> setNotifications({required bool on});

  Future<void> setNightSound({required bool on});
}
