/// 서버 값(가구 상태, `hourly_activity` 시간 칸, 알림)을 활동 화면(F8)의 글자로 바꾼다.
/// 시간 칸은 A1 설계 5.3절 표, 여러 시간을 묶은 값은 같은 절 끝 규칙을 따른다 (I3 7절).
/// - 기록이 없는 시간(행이 없거나 `covered_min` = 0)은 0이 아니라 "기록 없음"이다.
/// - 서버는 시험 모드 기록을 집계에서 뺀다. 그래서 시험 모드 기기는 그래프가 비고,
///   화면은 0회 대신 그 까닭을 보인다.
library;

import 'dart:math';

import '../../alerts/data/alert_presenter.dart';
import '../../alerts/data/alert_rows.dart';
import '../../home/data/home_presenter.dart';
import '../../home/data/home_rows.dart';
import '../../life_settings/domain/life_settings.dart';
import '../domain/activity_models.dart';

/// 7일 그래프의 날 수 (오늘 포함)
const weekDays = 7;

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// [start]부터 [n]시간 안의 칸
List<HourRow> _within(List<HourRow> hours, DateTime start, int n) {
  final end = start.add(Duration(hours: n));
  return [
    for (final x in hours)
      if (!x.hour.isBefore(start) && x.hour.isBefore(end)) x,
  ];
}

/// 기록이 있는 시간의 감지 횟수 합. 기록이 있는 시간이 없으면 null.
int? _motionSum(Iterable<HourRow> hours) {
  final covered = hours.where((x) => x.covered);
  return covered.isEmpty ? null : covered.fold<int>(0, (s, x) => s + x.motion);
}

/// "10:04 기준". 지금 기록을 센 값이 아니면 그 까닭을 쓰고 false.
(String, bool) _badge(
  HouseholdRow h,
  DateTime now, {
  required bool testMode,
  required bool pending,
}) {
  final at = h.statusAt;
  if (pending) return ('집계 전', false);
  if (testMode) return ('시험 모드', false);
  if (at == null) return ('기기 없음', false);
  if (now.difference(at) > statusStale) return ('서버 갱신 지연', false);
  return ('${when(at, now)} 기준', true);
}

/// 그래프가 비어 보이는 까닭. 기록이 있으면 null.
String? _notice(
  HouseholdRow h, {
  required bool covered,
  required bool test,
  required bool pending,
  required String period,
  required String empty,
}) {
  if (pending) return '움직임 기록은 아직 집계 전이에요';
  if (covered) return null;
  // 홈(F3)과 같은 말을 쓴다
  if (test) return '시험 모드라 $period 움직임을 그래프에 넣지 않았어요';
  if (h.deviceId == null) return '등록된 기기가 없어요. 기기를 등록하면 여기에 보여요';
  return empty;
}

/// C2 오늘. [hours]에는 어제 0시부터의 칸이 있어야 "어제 이 시간"을 견줄 수 있다.
TodayActivity presentToday(
  HouseholdRow h, {
  required DateTime now,
  List<HourRow> hours = const [],
  bool testMode = false,
  bool activityPending = false,
  DateTime? installedAt,
  LifeSettings settings = LifeSettings.defaults,
}) {
  final start = kstDayStart(now);
  final n = hourOf(now).difference(start).inHours + 1;
  final today = _within(hours, start, n);
  final byHour = {for (final x in today) x.hour.toUtc(): x};
  final bars = hourlyBars(today, start, n);
  final test = testMode || today.any((x) => x.testN > 0);
  final total = _motionSum(today);
  final (badge, live) = _badge(
    h,
    now,
    testMode: testMode,
    pending: activityPending,
  );

  // 진행 중인 지금 시간은 견주지 않는다. 끝난 시간끼리 어제와 견준다 (5.3절 끝)
  final ended = n - 1;
  final yesterday = _motionSum(
    _within(hours, start.subtract(const Duration(days: 1)), ended),
  );
  final compare = activityPending
      ? '아직 집계 전이에요'
      : ended == 0
      ? '어제와는 1시부터 견줘요'
      : yesterday == null
      ? '어제 이 시간은 기록 없음'
      : '어제 $ended시까지 $yesterday회';

  // 한 시간 내내 기록이 있고(빈 칸 없음) 움직임이 0인 시간이 이어진 가장 긴 구간.
  // 빈 칸이 있는 시간은 0이어도 "움직임 없음"이 아니다 (5.3절 표 7·8행). 분 단위는 다루지 않는다.
  var restFrom = 0;
  var restHours = 0;
  var run = 0;
  for (var i = 0; i < ended; i++) {
    final x = byHour[start.add(Duration(hours: i))];
    if (x != null && x.coveredMin >= 60 && x.motion == 0) {
      run++;
      if (run > restHours) {
        restHours = run;
        restFrom = i - run + 1;
      }
    } else {
      run = 0;
    }
  }
  final endedCovered = today.any(
    (x) => x.covered && x.hour.isBefore(hourOf(now)),
  );
  // 가구의 주무시는 시간에 걸친 시간이 있으면 "밤 포함" (F14)
  final night = [for (var i = restFrom; i < restFrom + restHours; i++) i]
      .any(settings.nightTouchesHour);

  final t = h.tempC;
  final rh = h.humidity;
  final envAt = h.envAt;
  final envWhen = envAt != null && now.difference(envAt) > envStale
      ? when(envAt, now)
      : '지금';

  return TodayActivity(
    alias: h.alias ?? '이름 없는 가구',
    motionCount: activityPending
        ? '집계 전'
        : total == null
        ? (test ? '시험 모드' : '기록 없음')
        : '$total회',
    motionCompare: compare,
    longestRest: restHours > 0 ? span(Duration(hours: restHours)) : '-',
    longestRestRange: activityPending
        ? '아직 집계 전이에요'
        : restHours > 0
        ? '$restFrom시 ~ ${restFrom + restHours}시${night ? ' · 밤 포함' : ''}'
        : endedCovered
        ? '한 시간 내내 쉰 때가 없어요'
        : test
        ? '시험 모드'
        : '기록 없음',
    statusBadge: badge,
    live: live,
    hourlyMotion: bars,
    motionNote: barsNote(
      today,
      start,
      bars,
      pending: activityPending,
      installedAt: installedAt,
    ),
    temperatures: [
      for (var i = 0; i < n; i++)
        byHour[start.add(Duration(hours: i))]?.tempAvg,
    ],
    humidities: [
      for (var i = 0; i < n; i++) byHour[start.add(Duration(hours: i))]?.humAvg,
    ],
    temperatureNow: t == null
        ? '온도 기록 없음'
        : '$envWhen ${t.toStringAsFixed(1)}°C${h.envSimulated ? ' (시험)' : ''}',
    humidityNow: rh == null ? '습도 기록 없음' : '$envWhen ${rh.round()}%',
    notice: _notice(
      h,
      covered: total != null,
      test: test,
      pending: activityPending,
      period: '오늘',
      empty: '오늘 받은 움직임 기록이 아직 없어요',
    ),
    nightFrom: settings.nightFrom,
    nightTo: settings.nightTo,
  );
}

/// C3 7일. [hours]는 6일 전 0시부터, [alerts]는 최근 30일 것이다.
WeekActivity presentWeek(
  HouseholdRow h, {
  required DateTime now,
  List<HourRow> hours = const [],
  List<AlertRow> alerts = const [],
  bool testMode = false,
  bool activityPending = false,
  DateTime? installedAt,
}) {
  final start = kstDayStart(now).subtract(const Duration(days: weekDays - 1));
  final n = hourOf(now).difference(start).inHours + 1;
  final week = _within(hours, start, n);
  final byHour = {for (final x in week) x.hour.toUtc(): x};
  final test = testMode || week.any((x) => x.testN > 0);

  final daily = [
    for (var d = 0; d < weekDays; d++)
      _motionSum(_within(week, start.add(Duration(days: d)), 24))?.toDouble(),
  ];
  // 하루 평균은 끝난 날 가운데 기록이 있는 날로 낸다 (오늘은 진행 중)
  final done = daily.take(weekDays - 1).whereType<double>().toList();

  String motionNote() {
    const base = '하루 감지 횟수';
    if (activityPending) return '$base · 아직 집계 전';
    if (test) return '$base · 시험 모드 기록은 빼요';
    // 빠진 시간 수와 기록으로 덮인 비율 (5.3절 "여러 시간을 묶은 값").
    // 대상은 기기를 이 가구에 연결한 뒤의 끝난 시간이다.
    final from = installedAt == null || installedAt.isBefore(start)
        ? start
        : hourOf(installedAt);
    final target = hourOf(now).difference(from).inHours;
    if (target <= 0) return base;
    var minutes = 0;
    var missing = 0;
    for (var i = 0; i < target; i++) {
      final x = byHour[from.add(Duration(hours: i))];
      if (x == null || !x.covered) {
        missing++;
      } else {
        minutes += min(x.coveredMin, 60);
      }
    }
    if (minutes == target * 60) return base;
    final percent = minutes * 100 ~/ (target * 60);
    return missing == 0
        ? '$base · 기록 $percent%'
        : '$base · 빠진 시간 $missing개 · 기록 $percent%';
  }

  // 기준과 견주는 범위는 평균이 아니라 최저·최고로 만든다 (5.3절 "온습도 그래프")
  String range(
    String label,
    Iterable<double?> lows,
    Iterable<double?> highs,
    String unit,
  ) {
    final lo = lows.whereType<double>();
    final hi = highs.whereType<double>();
    if (lo.isEmpty || hi.isEmpty) return '$label 기록 없음';
    return '$label ${lo.reduce(min).floor()}~${hi.reduce(max).ceil()}$unit';
  }

  // 지난 30일 알림 이유. 시험 알림은 통계에서 뺀다 (I3 1절 7번, 10절 9번)
  final since = now.subtract(const Duration(days: statsDays));
  final recent = alerts.where((a) => a.createdAt.isAfter(since)).toList();
  final real = recent.where((a) => !a.testMode).toList();
  final skipped = recent.length - real.length;
  AlertReason reason(
    AlertReasonKind kind,
    String label,
    bool Function(String kind) match,
  ) {
    final mine = real.where((a) => match(a.kind)).toList()
      ..sort((a, b) => a.shownAt.compareTo(b.shownAt));
    return AlertReason(
      kind: kind,
      count: mine.length,
      label: mine.isEmpty ? label : '$label (${md(mine.last.shownAt)})',
    );
  }

  return WeekActivity(
    average: activityPending
        ? '집계 전'
        : done.isEmpty
        ? '기록 없음'
        : '평균 ${(done.reduce((a, b) => a + b) / done.length).round()}회',
    dayLabels: [
      for (var d = 0; d < weekDays; d++)
        d == weekDays - 1
            ? '오늘'
            : _weekdays[kst(start.add(Duration(days: d))).weekday - 1],
    ],
    dailyMotion: daily,
    motionNote: motionNote(),
    temperatures: [
      for (var i = 0; i < n; i++)
        byHour[start.add(Duration(hours: i))]?.tempAvg,
    ],
    humidities: [
      for (var i = 0; i < n; i++) byHour[start.add(Duration(hours: i))]?.humAvg,
    ],
    temperatureRange: range(
      '온도',
      week.map((x) => x.tempMin),
      week.map((x) => x.tempMax),
      '°C',
    ),
    humidityRange: range(
      '습도',
      week.map((x) => x.humMin),
      week.map((x) => x.humMax),
      '%',
    ),
    reasons: [
      reason(
        AlertReasonKind.emergency,
        kindLabel('emergency'),
        (k) => k == 'emergency',
      ),
      reason(
        AlertReasonKind.noResponse,
        kindLabel('no_response'),
        (k) => k == 'no_response',
      ),
      reason(
        AlertReasonKind.temperature,
        '실내 온도',
        (k) => k == 'temp_high' || k == 'temp_low',
      ),
      reason(
        AlertReasonKind.offline,
        kindLabel('offline'),
        (k) => k == 'offline',
      ),
    ],
    reasonNote: skipped > 0 ? '알림이 온 이유 · 시험 알림 $skipped건은 빼요' : '알림이 온 이유',
    notice: _notice(
      h,
      covered: week.any((x) => x.covered),
      test: test,
      pending: activityPending,
      period: '최근 7일',
      empty: '최근 7일 동안 받은 움직임 기록이 없어요',
    ),
  );
}
