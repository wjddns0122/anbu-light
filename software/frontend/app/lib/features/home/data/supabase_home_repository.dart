import 'package:supabase_flutter/supabase_flutter.dart';

import '../../alerts/data/alert_rows.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';
import 'home_presenter.dart';
import 'home_rows.dart';

/// 홈(F3)을 Supabase에서 읽는다 (I3 3·4·7절).
/// 읽기는 RLS가 자기 가구만 준다 (B2).
class SupabaseHomeRepository implements HomeRepository {
  SupabaseHomeRepository(this._client, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final SupabaseClient _client;
  final DateTime Function() _now;

  static const _alertColumns =
      'id, alert_no, household_id, kind, stage, state, test_mode, '
      'occurred_at, created_at, closed_at, close_reason, '
      'last_motion_at, check_started_at, '
      'alert_actions(actor, type, created_at, member_id, '
      'member:members(display_name, role))';

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    final now = _now();
    // 내 가구는 몇 개뿐이라 모두 읽고 고른다. 개발용 화면의 가짜 가구 ID도
    // uuid 오류 없이 첫 가구로 돌아간다.
    final rows = await _client
        .from('household_status')
        .select(HouseholdRow.columns)
        // Dart의 order는 기본이 내림차순이다
        .order('status_rank', ascending: true)
        .order('alias', ascending: true);
    if (rows.isEmpty) throw const NoHouseholdException();
    final all = [for (final r in rows) HouseholdRow.fromJson(r)];
    final h = all.firstWhere(
      (x) => x.householdId == householdId,
      orElse: () => all.first,
    );

    final device = h.deviceId == null
        ? null
        : await _client
              .from('device_status')
              .select('ask_times, test_mode, activity_at')
              .eq('device_id', h.deviceId!)
              .eq('household_id', h.householdId)
              .maybeSingle();
    final testMode = device?['test_mode'] as bool? ?? false;

    if (h.status == 'emergency' || h.status == 'alert') {
      final id = h.openAlertId;
      final alert = id == null
          ? null
          : await _client
                .from('alerts')
                .select(_alertColumns)
                .eq('id', id)
                .maybeSingle();
      return presentHome(
        h,
        now: now,
        testMode: testMode,
        alert: alert == null ? null : AlertRow.fromJson(alert),
      );
    }

    // 지금 기기를 이 가구에 연결한 시각. 그 전의 소식·시간은 이 가구 것이 아니다 (I3 7절).
    final assigned = await _client
        .from('device_assignments')
        .select('valid_from')
        .eq('household_id', h.householdId)
        .isFilter('valid_to', null)
        .order('valid_from', ascending: false)
        .limit(1)
        .maybeSingle();
    final installedAt = assigned == null
        ? null
        : DateTime.parse(assigned['valid_from'] as String);
    if (h.status == 'offline') {
      return presentHome(
        h,
        now: now,
        testMode: testMode,
        installedAt: installedAt,
      );
    }

    // 정상은 오늘 0시부터, 확인 중은 최근 24시간을 그린다
    final todayStart = kstDayStart(now);
    final recent = now.toUtc().subtract(const Duration(hours: checkingHours));
    final from = todayStart.isBefore(recent) ? todayStart : recent;
    final hours = await _client
        .from('hourly_activity')
        .select(HourRow.columns)
        .eq('household_id', h.householdId)
        .gte('hour', from.toIso8601String());
    return presentHome(
      h,
      now: now,
      hours: [for (final r in hours) HourRow.fromJson(r)],
      askTimes: device == null ? const [] : DeviceNow.fromJson(device).askTimes,
      testMode: testMode,
      activityPending: device != null && device['activity_at'] == null,
      installedAt: installedAt,
    );
  }
}
