import 'settings_models.dart';

abstract interface class SettingsRepository {
  Future<MyProfile> fetchProfile();

  /// 맡은 가구 모두: 가구 ID → 별칭
  Future<Map<String, String>> fetchHouseholdAliases();

  /// 이 가구의 알림을 함께 받는 보호자 수 (나 포함)
  Future<int> countGuardians(String householdId);

  /// 빈 문자열이면 이름을 지운다. 실패하면 [SettingsException].
  Future<void> updateName(String name);

  /// 숫자만. null이면 지운다. 실패하면 [SettingsException].
  Future<void> updatePhone(String? phone);
}

/// 저장하지 못한 까닭 (화면에 그대로 보인다)
class SettingsException implements Exception {
  const SettingsException(this.message);

  final String message;

  @override
  String toString() => 'SettingsException: $message';
}
