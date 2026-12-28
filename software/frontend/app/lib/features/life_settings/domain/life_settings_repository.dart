import 'life_settings.dart';

/// 가구의 생활 시간 (F14, 서버 B14).
abstract interface class LifeSettingsRepository {
  /// 정한 적이 없으면 [LifeSettings.defaults], 서버에 아직 이 기능이 없으면
  /// [LifeSettings.notReady].
  Future<LifeSettings> fetch(String householdId);

  /// 주무시는 시간·확인 시작·외출을 함께 저장한다. 외출을 끝내려면 `awayUntil`을 null로.
  /// 실패하면 [LifeSettingsException].
  Future<void> save(String householdId, LifeSettings value);
}

/// 저장하지 못한 까닭 (화면에 그대로 보인다)
class LifeSettingsException implements Exception {
  const LifeSettingsException(this.message);

  final String message;

  @override
  String toString() => 'LifeSettingsException: $message';
}
