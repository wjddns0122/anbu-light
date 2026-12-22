/// 서버 값(`home_rows.dart`)을 홈 화면(F3)의 글자로 바꾼다.
/// 서버는 원값만 주고 "2분 전" 같은 글은 앱이 만든다 (I3 1절 2번).
library;

import '../../alerts/data/alert_presenter.dart';
import '../../alerts/data/alert_rows.dart';
import '../domain/home_state.dart';
import 'home_rows.dart';

/// 무동작 판정값. A2 전까지 앱 상수로 둔다 (I3 7절 끝).
const quietThreshold = Duration(hours: 8);

/// 기기의 밤 시간 (KST 22~7시). 이때는 움직임이 없어도 본인 확인을 시작하지 않는다
/// (펌웨어 `night`, I3 7절). 아침 7시가 되면 기기는 시간을 처음부터 다시 센다.
bool isNight(DateTime now) {
  final hour = kst(now).hour;
  return hour >= 22 || hour < 7;
}

/// 본인 확인에서 여쭤보는 횟수 (5분 간격 3번)
const askLimit = 3;

/// 끊김 단계 (PRD D5·S5): 10분 끊김 표시, 1시간 보호자 알림, 6시간 기관
const offlineShown = Duration(minutes: 10);
const offlineGuardian = Duration(hours: 1);
const offlineAgency = Duration(hours: 6);

/// 서버 갱신이 이보다 늦으면 "서버 갱신 지연"을 함께 보인다 (I3 3절)
const statusStale = Duration(minutes: 3);

/// 온도 기준 (15℃ 이하·33℃ 이상)
const tempLow = 15.0;
const tempHigh = 33.0;

/// 확인 중 화면의 움직임 막대 수 (최근 n시간)
const checkingHours = 24;

HomeState presentHome(
  HouseholdRow h, {
  required DateTime now,
  List<HourRow> hours = const [],
  List<DateTime> askTimes = const [],
  bool testMode = false,
  bool activityPending = false,
  AlertRow? alert,
}) {
  return switch (h.status) {
    'emergency' || 'alert' => _alert(h, alert, now),
    'offline' => _offline(h, now),
    'checking' => _checking(h, now, hours, askTimes),
    _ => _normal(h, now, hours, testMode, activityPending),
  };
}

String _alias(HouseholdRow h) => h.alias ?? '이름 없는 가구';

/// 가구 이름 아래 줄. 상태와 따로 알려야 하는 것을 함께 보인다 (I3 3절).
String _device(HouseholdRow h, DateTime now) => [
  h.deviceId ?? '등록된 기기 없음',
  if (h.statusAt != null && now.difference(h.statusAt!) > statusStale)
    '서버 갱신 지연',
  // 다시 연결된 뒤 남은 끊김 알림은 상태에 나타나지 않는다
  if (h.openAlertCount > 0 && h.status != 'emergency' && h.status != 'alert')
    '열린 알림 ${h.openAlertCount}개',
  if (h.sensorErrorAt != null) '센서 점검 필요',
  if (h.staffCount == 0) '아직 기관에 연결되지 않음',
].join(' · ');

String _checked(HouseholdRow h, DateTime now) {
  final at = h.statusAt;
  if (at == null) return '';
  return '${when(at, now)} 기준';
}

/// 오늘 0시(KST)를 UTC로
DateTime kstDayStart(DateTime now) {
  final k = kst(now);
  return DateTime.utc(
    k.year,
    k.month,
    k.day,
  ).subtract(const Duration(hours: 9));
}

/// [start]부터 [n]시간의 시간별 감지 횟수. 기록이 없는 시간은 null (I3 7절).
List<double?> _bars(List<HourRow> hours, DateTime start, int n) {
  final byHour = {
    for (final h in hours.where((h) => h.covered))
      h.hour.toUtc(): h.motion.toDouble(),
  };
  return [for (var i = 0; i < n; i++) byHour[start.add(Duration(hours: i))]];
}

/// 그래프 설명. 비어 보이는 까닭(시험 모드·기록 없음)을 알린다 (A1 설계 5.3절).
String _barsNote(List<HourRow> hours, DateTime start, List<double?> bars) {
  const base = '시간별 감지 횟수';
  if (hours.any((h) => !h.hour.isBefore(start) && h.testN > 0)) {
    return '$base · 시험 모드 기록은 빼요';
  }
  return bars.contains(null) ? '$base · 옅은 칸은 기록 없음' : base;
}

/// [start]부터 [n]칸의 축. 글자는 같은 간격으로 놓이므로 그 자리의 실제 시각을 쓴다.
List<String> _axis(DateTime start, int n) {
  final parts = n < 4
      ? 1
      : n < 12
      ? 2
      : n < 18
      ? 3
      : 4;
  return [
    for (var i = 0; i < parts; i++)
      '${kst(start.add(Duration(hours: (i * n / parts).round()))).hour}시',
    '지금',
  ];
}

DateTime _hourOf(DateTime now) {
  final u = now.toUtc();
  return DateTime.utc(u.year, u.month, u.day, u.hour);
}

NormalHome _normal(
  HouseholdRow h,
  DateTime now,
  List<HourRow> hours,
  bool testMode,
  bool activityPending,
) {
  final lastMotion = h.lastMotionAt;
  final quiet = lastMotion == null ? null : now.difference(lastMotion);

  final start = kstDayStart(now);
  // 고리는 기기가 센 시간으로 채운다. 밤에는 세지 않고 아침 7시부터 다시 센다.
  // 가운데 글자는 실제로 움직임이 없던 시간 그대로다.
  final night = !testMode && isNight(now);
  final morning = start.add(const Duration(hours: 7));
  final overnight =
      !testMode && !night && lastMotion != null && lastMotion.isBefore(morning);
  final counted = night
      ? Duration.zero
      : overnight
      ? now.difference(morning)
      : quiet;
  final n = _hourOf(now).difference(start).inHours + 1;
  final today = [
    for (final x in hours)
      if (!x.hour.isBefore(start)) x,
  ]..sort((a, b) => a.hour.compareTo(b.hour));
  final motion = _bars(today, start, n);

  HourRow? peak;
  for (final x in today.where((x) => x.covered && x.motion > 0)) {
    if (peak == null || x.motion > peak.motion) peak = x;
  }

  final seen = h.lastSeenAt;
  final seenAgo = seen == null ? null : ago(seen, now);
  return NormalHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now),
    checkedAt: _checked(h, now),
    quietLabel: quiet == null ? '-' : span(quiet),
    quietFraction: quiet == null || counted == null
        ? 0
        : (counted.inSeconds / quietThreshold.inSeconds).clamp(0, 1),
    // 시험 모드면 실제 판정값 대신 시험 모드임을 보인다 (I3 7절 끝)
    thresholdLabel: testMode
        ? '시험 모드'
        : night
        ? '밤 시간'
        : overnight
        ? '밤 포함'
        : '/ ${span(quietThreshold)}',
    lastMotionText: lastMotion == null
        ? '아직 움직임 기록이 없어요'
        : '${when(lastMotion, now)}에 움직임이 있었어요',
    lastSeenText: seenAgo == null
        ? '기기 소식을 기다리고 있어요'
        : seenAgo == '방금'
        ? '방금 기기 소식이 왔어요'
        : '$seenAgo에 기기 소식이 왔어요',
    env: EnvTrend(
      temperatureLabel: h.tempC == null
          ? '-'
          : '${h.tempC!.toStringAsFixed(1)}°C${h.envSimulated ? ' (시험)' : ''}',
      humidityLabel: h.humidity == null ? '-' : '${h.humidity!.round()}%',
      temperatures: [
        for (final x in today)
          if (x.tempAvg != null) x.tempAvg!,
      ],
      humidities: [
        for (final x in today)
          if (x.humAvg != null) x.humAvg!,
      ],
    ),
    todayMotion: motion,
    todayAxis: _axis(start, n),
    motionNote: _barsNote(today, start, motion),
    // 시험 모드의 기기는 시각으로 밤을 정하지 않는다
    quietNote: testMode
        ? '시험 모드라 더 빨리 확인을 시작해요'
        : night
        ? '밤에는 쉬고 아침 7시부터 다시 세요'
        : overnight
        ? '아침 7시부터 ${span(quietThreshold)}이 되면 확인을 시작해요'
        : '${span(quietThreshold)}이 되면 확인을 시작해요',
    insight: activityPending
        ? '움직임 기록은 아직 집계 전이에요'
        : peak == null && today.any((x) => x.testN > 0)
        ? '시험 모드라 오늘 움직임을 그래프에 넣지 않았어요'
        : peak == null
        ? '오늘 받은 움직임 기록이 아직 없어요'
        : '${kst(peak.hour).hour}시에 가장 많이 움직였어요',
  );
}

CheckingHome _checking(
  HouseholdRow h,
  DateTime now,
  List<HourRow> hours,
  List<DateTime> askTimes,
) {
  final lastMotion = h.lastMotionAt;
  final quiet = lastMotion == null ? null : now.difference(lastMotion);
  final started = h.checkStartedAt ?? now;

  final asks = [...askTimes]..sort();
  final attempts = [
    for (var i = 0; i < askLimit; i++)
      if (i < asks.length)
        AskAttempt(
          title: '${i + 1}번째 · ${hm(asks[i])}',
          result: i == asks.length - 1 ? '지금 여쭤보는 중' : '대답 없음',
          current: i == asks.length - 1,
        )
      else
        AskAttempt(title: '${i + 1}번째', result: '기다리는 중'),
  ];

  final end = _hourOf(now);
  final start = end.subtract(const Duration(hours: checkingHours - 1));
  final motion = _bars(hours, start, checkingHours);
  var quietFrom = checkingHours;
  if (lastMotion != null) {
    final i = lastMotion.toUtc().difference(start).inHours + 1;
    quietFrom = i.clamp(0, checkingHours);
  }
  return CheckingHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now),
    elapsedLabel: quiet == null ? '-' : span(quiet),
    elapsedCaption: '${span(now.difference(started))}째',
    headline: '가족 목소리로 여쭤보는 중이에요',
    sinceText: lastMotion == null
        ? '움직임 기록이 없어요'
        : '${when(lastMotion, now)} 이후 움직임이 없어요',
    attempts: attempts,
    note:
        '버튼을 누르시면 바로 정상으로 돌아가요. '
        '$askLimit번 모두 대답이 없으면 알림을 보내요.',
    motion: motion,
    quietFrom: quietFrom,
    axis: _axis(start, checkingHours),
    motionNote: _barsNote(hours, start, motion),
    quietBadge: quiet == null ? '기록 없음' : span(quiet),
  );
}

OfflineHome _offline(HouseholdRow h, DateTime now) {
  final seen = h.lastSeenAt;
  final gone = seen == null ? null : now.difference(seen);

  String clock(Duration d) =>
      '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';

  EscalationStep step(String label, Duration after) {
    final at = seen!.add(after);
    final done = !now.isBefore(at);
    return EscalationStep(
      label: label,
      time: done ? when(at, now) : '${when(at, now)} 예정',
      done: done,
    );
  }

  final t = h.tempC;
  return OfflineHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now),
    offlineLabel: gone == null ? '-' : clock(gone),
    offlineFraction: gone == null
        ? 1
        : (gone.inSeconds / offlineAgency.inSeconds).clamp(0, 1),
    sinceText: seen != null
        ? '${when(seen, now)} 이후 기기 소식이 없어요'
        : h.deviceId == null
        ? '등록된 기기가 없어요'
        : '아직 기기 소식을 받은 적이 없어요',
    // 본인 확인 중에 끊겼으면 함께 보인다 (I3 3절 "확인 중 끊김")
    note: h.checkStartedAt == null
        ? '끊긴 동안은 움직임을 알 수 없어요'
        : '확인 중 끊김 · 어르신께 여쭤보던 중에 끊겼어요',
    escalation: seen == null
        ? const []
        : [
            step('10분 · 끊김 표시', offlineShown),
            step('1시간 · 보호자 알림', offlineGuardian),
            step(
              h.staffCount == 0 ? '6시간 · 아직 기관에 연결되지 않음' : '6시간 · 기관에도 표시',
              offlineAgency,
            ),
          ],
    checklist: const [
      '어르신께 전화해 보세요',
      '기기 플러그가 꽂혀 있나요?',
      '집 와이파이 공유기가 켜져 있나요?',
      '정전은 아니었나요?',
    ],
    lastRecord: LastRecord(
      timeLabel: h.lastMotionAt == null
          ? '움직임 기록 없음'
          : '${when(h.lastMotionAt!, now)} 움직임',
      envText: t == null
          ? '온습도 기록 없음'
          : '실내 ${t.toStringAsFixed(1)}°C${h.envSimulated ? ' (시험)' : ''}'
                '${h.humidity == null ? '' : ' · 습도 ${h.humidity!.round()}%'}',
      warning: t == null
          ? null
          : t <= tempLow
          ? '온도 낮음'
          : t >= tempHigh
          ? '온도 높음'
          : null,
    ),
  );
}

AlertHome _alert(HouseholdRow h, AlertRow? a, DateTime now) {
  final emergency = h.status == 'emergency';
  final test = a?.testMode ?? false ? '[시험] ' : '';
  final kind = a?.kind ?? (emergency ? 'emergency' : 'alert');
  // 온도·끊김은 알림 상세와 같은 글을 쓴다 (끝난 상황을 이어지는 것처럼 쓰지 않는다)
  final live = a != null && (kind == 'offline' || kind.startsWith('temp'))
      ? situation(a, now)
      : null;
  final title =
      live?.$1 ??
      switch (kind) {
        'emergency' => '비상 버튼을 눌렀어요',
        'no_response' => '대답 없음',
        'temp_high' => '실내 온도가 높아요',
        'temp_low' => '실내 온도가 낮아요',
        'offline' => '기기 소식이 없어요',
        _ => '알림이 있어요',
      };
  final description =
      live?.$2 ??
      switch (kind) {
        'emergency' =>
          '어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. '
              '${h.staffCount == 0 ? '아직 기관에 연결되지 않아 보호자에게만 알렸어요.' : '기관에도 같이 알렸어요.'}',
        'no_response' => '오랫동안 움직임이 없어 가족 목소리로 여쭤봤지만 대답이 없었어요.',
        'temp_high' => '실내 온도가 높은 상태가 이어지고 있어요.',
        'temp_low' => '실내 온도가 낮은 상태가 이어지고 있어요.',
        _ => '알림 내용을 확인해 주세요.',
      };

  // 알림 뒤에 버튼을 누르셨으면 보호자가 가장 먼저 알아야 한다 (알림 상세와 같게)
  final late = kind == 'no_response' ? a?.last('check_ok_late') : null;
  final answered = late == null
      ? ''
      : ' ${when(late.createdAt, now)}에 늦게 버튼을 누르셨어요.';

  final parts = <String>[];
  if (a != null) {
    final ack = a.firstAcknowledged;
    if (ack != null) {
      parts.add('${subj(actorName(ack))} ${when(ack.createdAt, now)}에 확인');
    }
    parts.add(switch (a.state) {
      'visit_requested' => '방문 요청함',
      'acknowledged' => '처리 중',
      'closed' => '방금 닫힌 알림이에요',
      _ => '아직 아무도 확인하지 않았어요',
    });
  }
  if (h.openAlertCount > 1) parts.add('열린 알림 ${h.openAlertCount}개');

  return AlertHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now),
    emergency: emergency,
    alertId: a?.id ?? h.openAlertId ?? '',
    title: '$test$title',
    time: a == null ? '' : when(a.shownAt, now),
    description: '$description$answered',
    progressText: parts.isEmpty ? '알림 탭에서 확인해 주세요' : parts.join(' · '),
  );
}
