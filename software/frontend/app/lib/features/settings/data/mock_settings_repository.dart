import '../../../core/domain/household_status.dart';
import '../domain/settings_models.dart';
import '../domain/settings_repository.dart';

class MockSettingsRepository implements SettingsRepository {
  const MockSettingsRepository();

  @override
  Future<SettingsData> fetchSettings() async => const SettingsData(
        guardianName: '보호자5',
        maskedEmail: 'b•••@example.com',
        householdAlias: '하계동 E',
        householdStatus: HouseholdStatus.normal,
        familyCount: '2명',
        notificationsOn: true,
        nightSoundOn: true,
      );

  @override
  Future<void> setNotifications({required bool on}) async {}

  @override
  Future<void> setNightSound({required bool on}) async {}
}
