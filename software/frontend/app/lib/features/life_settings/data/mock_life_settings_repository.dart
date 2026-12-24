import '../domain/life_settings.dart';
import '../domain/life_settings_repository.dart';

/// 개발용 화면과 시험에서 쓰는 생활 시간. 앱을 끄면 처음(기본값)으로 돌아간다.
class MockLifeSettingsRepository implements LifeSettingsRepository {
  MockLifeSettingsRepository({DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  final _saved = <String, LifeSettings>{};

  /// 저장한 사람으로 보일 이름 (mock 로그인)
  static const me = '보호자5';

  @override
  Future<LifeSettings> fetch(String householdId) async =>
      _saved[householdId] ?? LifeSettings.defaults;

  @override
  Future<void> save(String householdId, LifeSettings value) async {
    _saved[householdId] = LifeSettings(
      nightFrom: value.nightFrom,
      nightTo: value.nightTo,
      idleLimitMin: value.idleLimitMin,
      // 서버처럼 지난 시각은 부재 없음으로 저장한다
      awayUntil: value.awayUntil != null && value.awayUntil!.isAfter(_now())
          ? value.awayUntil
          : null,
      updatedAt: _now(),
      updatedBy: me,
    );
  }
}
