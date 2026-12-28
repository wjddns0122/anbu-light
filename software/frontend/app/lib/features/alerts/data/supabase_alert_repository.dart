import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';
import 'alert_presenter.dart';
import 'alert_rows.dart';
import 'mock_alert_repository.dart';

/// 알림(F4)을 Supabase에서 읽고 처리 함수를 부른다 (I3 5·6절).
/// 읽기는 RLS가 자기 가구의 알림만 준다 (B2).
class SupabaseAlertRepository implements AlertRepository {
  SupabaseAlertRepository(this._client, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final SupabaseClient _client;
  final DateTime Function() _now;

  static const _alertColumns =
      'id, alert_no, household_id, kind, stage, state, test_mode, '
      'occurred_at, created_at, closed_at, close_reason, '
      'last_motion_at, check_started_at, '
      'household:households(alias), '
      'alert_actions(actor, type, created_at, member_id, '
      'member:members(display_name, role))';

  @override
  Future<AlertList> fetchAlerts() async {
    final now = _now();
    final since = now
        .subtract(const Duration(days: statsDays + 1))
        .toUtc()
        .toIso8601String();
    // 열린 알림은 오래돼도 모두, 지난 알림은 최근 30일 안에 닫힌 것만.
    // 닫힌 시각은 받은 시각 뒤라 최근 30일에 받은 알림(확인 시간 통계)도 들어온다.
    final rows = await _client
        .from('alerts')
        .select(_alertColumns)
        .or('state.neq.closed,closed_at.gte.$since')
        .order('created_at', ascending: false);
    final staff = await _client
        .from('household_status')
        .select('household_id, staff_count');
    return presentList(
      [for (final r in rows) AlertRow.fromJson(r)],
      now,
      unstaffed: {
        for (final r in staff)
          if (r['staff_count'] == 0) r['household_id'] as String,
      },
    );
  }

  /// 담당자가 배정된 가구인지. 없으면 기관 안내를 보이지 않는다 (I3 3절 "기관 연결").
  Future<bool> _staffed(String householdId) async {
    final row = await _client
        .from('household_status')
        .select('staff_count')
        .eq('household_id', householdId)
        .maybeSingle();
    return row?['staff_count'] != 0;
  }

  Future<AlertRow> _alert(String alertId) async {
    final alert = AlertRow.fromJson(
      await _client
          .from('alerts')
          .select(_alertColumns)
          .eq('id', alertId)
          .single(),
    );
    // 담당자가 방문 결과를 넣은 알림만 더 읽는다
    if (alert.last('visit_result') == null) return alert;
    try {
      final visit = await _client
          .from('visit_results')
          .select(
            'visited_at, met_with, reason, memo, member:members(display_name)',
          )
          .eq('alert_id', alertId)
          .maybeSingle();
      return visit == null ? alert : alert.withVisit(VisitRow.fromJson(visit));
    } on PostgrestException {
      // 결과를 읽지 못해도 알림은 보인다 (처리 기록에 "방문 결과 입력"이 남는다)
      return alert;
    }
  }

  @override
  Future<AlertDetail> fetchDetail(String alertId) async {
    final now = _now();
    final alert = await _alert(alertId);
    final device = await _client
        .from('device_status')
        .select(
          'last_seen_at, last_motion_at, temp_c, humidity, env_at, env_simulated, '
          'ask_times',
        )
        .eq('household_id', alert.householdId)
        .order('last_seen_at', ascending: false)
        .limit(1)
        .maybeSingle();
    var hours = const <HourMotion>[];
    if (alert.kind == 'no_response') {
      // 닫힌 알림은 닫을 때까지의 24시간을 보인다
      final until = alert.closedAt ?? now;
      final from = until
          .subtract(const Duration(hours: 24))
          .toUtc()
          .toIso8601String();
      final rows = await _client
          .from('hourly_activity')
          .select('hour, motion, covered_min')
          .eq('household_id', alert.householdId)
          .gte('hour', from)
          .lte('hour', until.toUtc().toIso8601String())
          .order('hour', ascending: true);
      hours = [for (final r in rows) HourMotion.fromJson(r)];
    }
    return presentDetail(
      alert,
      now: now,
      device: device == null ? null : DeviceNow.fromJson(device),
      hours: hours,
      staffed: await _staffed(alert.householdId),
    );
  }

  @override
  Future<void> acknowledge(String alertId) =>
      _call('ack_alert', {'p_alert_id': alertId});

  @override
  Future<void> requestVisit(String alertId) =>
      _call('request_visit', {'p_alert_id': alertId});

  @override
  Future<void> close(String alertId, CloseReason reason) =>
      _call('close_alert', {'p_alert_id': alertId, 'p_reason': reason.dbValue});

  /// 서버가 답한 오류는 보호자가 읽을 글로 바꾼다. 서버에 닿지 못한 오류는 그대로 던진다.
  Future<void> _call(String fn, Map<String, Object?> params) async {
    try {
      await _client.rpc<void>(fn, params: params);
    } on PostgrestException catch (e) {
      throw AlertActionException(switch (e.code) {
        // 함수가 서버에 없다 (앱이 서버보다 먼저 나간 경우)
        'PGRST202' => '아직 준비 중인 기능이에요.',
        _ when e.message == 'alert_not_found' =>
          '이 알림을 처리할 수 없어요. 가구 연결을 확인해 주세요.',
        // 그사이 닫힌 알림에 방문 요청 (I3 6절)
        _ when e.message == 'alert_already_closed' => '이미 닫힌 알림이에요.',
        _ => '처리하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      });
    }
  }

  @override
  Future<ClosedAlert> fetchClosed(String alertId) async {
    final alert = await _alert(alertId);
    return presentClosed(
      alert,
      staffed: await _staffed(alert.householdId),
      now: _now(),
    );
  }

  /// 개발용 화면 목록의 B4 미리 보기. 서버 데이터가 아니다.
  @override
  Future<List<PushPreview>> fetchPushPreviews() =>
      MockAlertRepository().fetchPushPreviews();
}
