import 'registration_models.dart';

abstract interface class RegistrationRepository {
  /// 연결된 가구가 있는지. 있으면 로그인한 뒤 기기 등록을 건너뛴다.
  Future<bool> hasHousehold();

  /// 앱에 보일 내 이름을 바꾼다.
  Future<void> updateName(String name);

  /// 기기를 새 가구에 등록하고 가구 ID를 돌려준다.
  /// 이미 내 가구에 등록된 기기면(응답을 못 받고 다시 누른 경우) 그 가구 ID를 준다.
  Future<String> register(DeviceClaim claim, String alias);

  /// [householdId]의 가구. null이거나 없으면 홈처럼 가장 급한 가구, 가구가 없으면 null.
  Future<RegisteredHousehold?> fetchHousehold(String? householdId);
}

/// 등록 실패. [message]는 보호자가 읽을 글이다.
class RegistrationException implements Exception {
  const RegistrationException(this.message);

  final String message;

  @override
  String toString() => 'RegistrationException($message)';
}
