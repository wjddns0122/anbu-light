import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/life_settings.dart';
import '../domain/life_settings_repository.dart';
import 'life_settings_presenter.dart';

/// 생활 시간(F14)을 Supabase에서 읽고 고친다 (B14 약속: 표 `household_settings`,
/// 함수 `update_household_settings`). 읽기는 RLS가 자기 가구 행만 준다.
class SupabaseLifeSettingsRepository implements LifeSettingsRepository {
  const SupabaseLifeSettingsRepository(this._client);

  final SupabaseClient _client;

  static const _table = 'household_settings';
  static const _plain =
      'night_from, night_to, idle_limit_min, away_until, updated_at';

  /// 부재가 끝난 때와 바꾼 사람 이름 (`updated_by` → `members`)
  static const _columns =
      '$_plain, away_ended_at, member:members(display_name)';

  static const _notReady = '아직 준비 중인 기능이에요.';

  @override
  Future<LifeSettings> fetch(String householdId) async {
    // maybeSingle은 실패하면 PostgREST 오류 코드를 잃으므로(코드 자리에 HTTP 상태)
    // 목록으로 읽는다. 가구당 한 행이다.
    Future<Map<String, dynamic>?> read(String columns) async {
      final rows = await _client
          .from(_table)
          .select(columns)
          .eq('household_id', householdId)
          .limit(1);
      return rows.firstOrNull;
    }

    Map<String, dynamic>? row;
    try {
      row = await read(_columns);
    } on PostgrestException catch (e) {
      // 표가 서버에 없다 (앱이 서버보다 먼저 나간 경우)
      if (e.code == 'PGRST205' || e.code == '42P01') {
        return LifeSettings.notReady;
      }
      // 바꾼 사람을 잇지 못하거나 부재가 끝난 때를 읽지 못하면 그것 없이 읽는다
      if (e.code != 'PGRST200' && e.code != '42703') rethrow;
      row = await read(_plain);
    }
    // 행이 없으면 아직 정하지 않은 가구다
    return row == null ? LifeSettings.defaults : lifeSettingsFromRow(row);
  }

  @override
  Future<void> save(String householdId, LifeSettings value) async {
    try {
      await _client.rpc<dynamic>(
        'update_household_settings',
        params: {
          'p_household_id': householdId,
          'p_night_from': clockText(value.nightFrom),
          'p_night_to': clockText(value.nightTo),
          'p_idle_limit_min': value.idleLimitMin,
          'p_away_until': value.awayUntil?.toUtc().toIso8601String(),
        },
      );
    } on PostgrestException catch (e) {
      throw LifeSettingsException(switch (e.message) {
        // 함수가 서버에 없다
        _ when e.code == 'PGRST202' => _notReady,
        'not_member' => '이 가구의 보호자나 담당자만 바꿀 수 있어요.',
        'invalid_input' =>
          '값을 다시 확인해 주세요. 주무시는 시간은 3~14시간, '
              '주무시는 시간과 확인 시작을 더해 24시간보다 짧게, 외출·부재는 30일 안이에요.',
        _ => '저장하지 못했어요. 잠시 뒤 다시 해 주세요.',
      });
    }
  }
}

/// 홈·활동이 쓰는 생활 시간. 읽지 못해도(서버에 아직 없음 등) 화면은 기본값으로 보인다.
Future<LifeSettings> readLifeSettings(
  SupabaseClient client,
  String householdId,
) async {
  try {
    return await SupabaseLifeSettingsRepository(client).fetch(householdId);
  } on PostgrestException {
    return LifeSettings.defaults;
  }
}

/// `household_settings` 한 행을 값으로. 시각(`time`)은 "22:00:00"으로 온다.
LifeSettings lifeSettingsFromRow(Map<String, dynamic> r) {
  int minute(Object? v, int fallback) {
    if (v is! String) return fallback;
    final p = v.split(':');
    final h = int.tryParse(p.first);
    final m = p.length > 1 ? int.tryParse(p[1]) : 0;
    return h == null || m == null ? fallback : h * 60 + m;
  }

  DateTime? at(String key) => switch (r[key]) {
    final String s => DateTime.parse(s),
    _ => null,
  };
  // 한 사람이라 객체로 온다. 목록으로 와도 읽는다.
  final member = switch (r['member']) {
    final List<dynamic> l => l.firstOrNull,
    final m => m,
  };
  final name = member is Map ? member['display_name'] : null;
  return LifeSettings(
    nightFrom: minute(r['night_from'], defaultNightFrom),
    nightTo: minute(r['night_to'], defaultNightTo),
    idleLimitMin: (r['idle_limit_min'] as num?)?.toInt() ?? defaultIdleLimitMin,
    awayUntil: at('away_until'),
    awayEndedAt: at('away_ended_at'),
    updatedAt: at('updated_at'),
    updatedBy: name is String && name.trim().isNotEmpty ? name : null,
  );
}
