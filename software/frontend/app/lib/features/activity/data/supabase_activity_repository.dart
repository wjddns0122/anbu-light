import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../alerts/data/alert_presenter.dart';
import '../../alerts/data/alert_rows.dart';
import '../../home/data/home_presenter.dart';
import '../../home/data/home_rows.dart';
import '../../home/data/supabase_home_repository.dart';
import '../../life_settings/data/supabase_life_settings_repository.dart';
import '../domain/activity_models.dart';
import '../domain/activity_repository.dart';
import 'activity_presenter.dart';

/// 활동(F8)을 Supabase에서 읽는다 (I3 7절, A1 `hourly_activity`).
/// 읽기는 RLS가 자기 가구만 준다 (B2). 가구는 홈과 같은 규칙으로 고른다.
class SupabaseActivityRepository implements ActivityRepository {
  SupabaseActivityRepository(this._client, {DateTime Function()? clock})
    : _now = clock ?? DateTime.now;

  final SupabaseClient _client;
  final DateTime Function() _now;

  /// 알림 이유(C3)에 쓰는 열. 시각과 시험 여부만 본다.
  static const _alertColumns =
      'id, household_id, kind, stage, state, test_mode, occurred_at, created_at';

  /// 기기의 시험 모드와 활동 집계 시각 (I3 4절). 기기가 없으면 null.
  Future<Map<String, dynamic>?> _device(HouseholdRow h) async =>
      h.deviceId == null
      ? null
      : await _client
            .from('device_status')
            .select('test_mode, activity_at')
            .eq('device_id', h.deviceId!)
            .eq('household_id', h.householdId)
            .maybeSingle();

  Future<List<HourRow>> _hours(String householdId, DateTime from) async {
    final rows = await _client
        .from('hourly_activity')
        .select(HourRow.columns)
        .eq('household_id', householdId)
        .gte('hour', from.toUtc().toIso8601String())
        .order('hour', ascending: true);
    return [for (final r in rows) HourRow.fromJson(r)];
  }

  @override
  Future<TodayActivity> fetchToday(String? householdId) async {
    final now = _now();
    final h = await readHousehold(_client, householdId);
    // 어제 이 시간과 견주려고 어제 0시부터 읽는다
    final from = kstDayStart(now).subtract(const Duration(days: 1));
    // 밤 띠는 가구의 주무시는 시간(F14)으로 그린다
    final (device, installedAt, hours, settings) = await (
      _device(h),
      readInstalledAt(_client, h.householdId),
      _hours(h.householdId, from),
      readLifeSettings(_client, h.householdId),
    ).wait;
    return presentToday(
      h,
      now: now,
      hours: hours,
      testMode: device?['test_mode'] as bool? ?? false,
      activityPending: device != null && device['activity_at'] == null,
      installedAt: installedAt,
      settings: settings,
    );
  }

  @override
  Future<WeekActivity> fetchWeek(String? householdId) async {
    final now = _now();
    final h = await readHousehold(_client, householdId);
    final from = kstDayStart(now).subtract(const Duration(days: weekDays - 1));
    final since = now.subtract(const Duration(days: statsDays));
    final (device, installedAt, hours, alerts) = await (
      _device(h),
      readInstalledAt(_client, h.householdId),
      _hours(h.householdId, from),
      _client
          .from('alerts')
          .select(_alertColumns)
          .eq('household_id', h.householdId)
          .gte('created_at', since.toUtc().toIso8601String()),
    ).wait;
    return presentWeek(
      h,
      now: now,
      hours: hours,
      alerts: [for (final r in alerts) AlertRow.fromJson(r)],
      testMode: device?['test_mode'] as bool? ?? false,
      activityPending: device != null && device['activity_at'] == null,
      installedAt: installedAt,
    );
  }
}
