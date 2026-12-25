import '../domain/settings_models.dart';
import '../domain/settings_repository.dart';

class MockSettingsRepository implements SettingsRepository {
  String _name = '보호자5';
  String? _phone;

  @override
  Future<MyProfile> fetchProfile() async =>
      MyProfile(name: _name, maskedEmail: 'b•••@example.com', phone: _phone);

  @override
  Future<Map<String, String>> fetchHouseholdAliases() async => const {};

  @override
  Future<int> countGuardians(String householdId) async => 2;

  @override
  Future<void> updateName(String name) async => _name = name;

  @override
  Future<void> updatePhone(String? phone) async => _phone = phone;
}
