import 'package:supabase_flutter/supabase_flutter.dart';

import '../../alerts/data/alert_rows.dart';
import '../../life_settings/data/supabase_life_settings_repository.dart';
import '../../life_settings/domain/life_settings.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';
import 'home_presenter.dart';
import 'home_rows.dart';

/// 보고 있는 가구의 상태 (I3 3절). [householdId]가 null이거나 내 가구가 아니면
/// 가장 급한 가구다. 연결된 가구가 없으면 [NoHouseholdException].
Future<HouseholdRow> readHousehold(
  SupabaseClient client,
  String? householdId,
) async {
  // 내 가구는 몇 개뿐이라 모두 읽고 고른다. 개발용 화면의 가짜 가구 ID도
  // uuid 오류 없이 첫 가구로 돌아간다.
  final rows = await client
      .from('household_status')
      .select(HouseholdRow.columns)
      // Dart의 order는 기본이 내림차순이다
      .order('status_rank', ascending: true)
      .order('alias', ascending: true);
  if (rows.isEmpty) throw const NoHouseholdException();
  final all = [for (final r in rows) HouseholdRow.fromJson(r)];
  return all.firstWhere(
    (x) => x.householdId == householdId,
    orElse: () => all.first,
  );
}

/// 지금 기기를 이 가구에 연결한 시각. 그 전의 소식·시간은 이 가구 것이 아니다 (I3 7절).
Future<DateTime?> readInstalledAt(
  SupabaseClient client,
  String householdId,
) async {
  final assigned = await client
      .from('device_assignments')
      .select('valid_from')
      .eq('household_id', householdId)
      .isFilter('valid_to', null)
      .order('valid_from', ascending: false)
      .limit(1)
      .maybeSingle();
  return assigned == null
      ? null
      : DateTime.parse(assigned['valid_from'] as String);
}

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

  /// 끊긴 뒤에 외출·부재가 끼었으면, 이 끊김으로 이미 만든 알림(닫은 것 포함)을 읽는다.
  /// 그렇지 않은 끊김은 시각만으로 단계를 알 수 있다. 읽지 못하면 없는 것으로 본다.
  Future<AlertRow?> _offlineAlert(HouseholdRow h, LifeSettings settings) async {
    final seen = h.lastSeenAt;
    if (seen == null) return null;
    final away = [
      settings.awayUntil,
      settings.awayEndedAt,
    ].any((t) => t != null && t.isAfter(seen));
    if (!away) return null;
    try {
      final rows = await _client
          .from('alerts')
          .select(_alertColumns)
          .eq('household_id', h.householdId)
          .eq('kind', 'offline')
          .eq('occurred_at', seen.toUtc().toIso8601String())
          .limit(1);
      return rows.isEmpty ? null : AlertRow.fromJson(rows.first);
    } on PostgrestException {
      return null;
    }
  }

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    final now = _now();
    final h = await readHousehold(_client, householdId);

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
      final row = id == null
          ? null
          : await _client
                .from('alerts')
                .select(_alertColumns)
                .eq('id', id)
                .maybeSingle();
      var alert = row == null ? null : AlertRow.fromJson(row);
      // 대표 알림은 가장 먼저 온 비상이다. 그것을 확인한 뒤 버튼을 또 누르셨으면
      // 아무도 확인하지 않은 새 비상을 보인다 (이미 "확인함"으로 보이지 않게).
      if (h.status == 'emergency' &&
          h.openAlertCount > 1 &&
          alert != null &&
          alert.state != 'open') {
        var unseen = _client
            .from('alerts')
            .select(_alertColumns)
            .eq('household_id', h.householdId)
            .eq('kind', 'emergency')
            .eq('state', 'open');
        // 시험 알림이 실제 비상을 가리지 않게 한다
        if (!alert.testMode) unseen = unseen.eq('test_mode', false);
        final rows = await unseen
            .order('test_mode', ascending: true)
            .order('created_at', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) alert = AlertRow.fromJson(rows.first);
      }
      return presentHome(h, now: now, testMode: testMode, alert: alert);
    }

    // 확인 시작·주무시는 시간·외출은 가구의 생활 시간(F14)을 따른다
    final (installedAt, settings) = await (
      readInstalledAt(_client, h.householdId),
      readLifeSettings(_client, h.householdId),
    ).wait;
    if (h.status == 'offline') {
      return presentHome(
        h,
        now: now,
        testMode: testMode,
        installedAt: installedAt,
        alert: await _offlineAlert(h, settings),
        settings: settings,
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
      settings: settings,
    );
  }
}
