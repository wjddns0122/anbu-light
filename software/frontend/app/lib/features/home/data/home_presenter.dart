/// 서버 값(`home_rows.dart`)을 홈 화면(F3)의 글자로 바꾼다.
/// 서버는 원값만 주고 "2분 전" 같은 글은 앱이 만든다 (I3 1절 2번).
library;

import '../../alerts/data/alert_presenter.dart';
import '../../alerts/data/alert_rows.dart';
import '../../life_settings/data/life_settings_presenter.dart';
import '../../life_settings/domain/life_settings.dart';
import '../domain/home_state.dart';
import 'home_rows.dart';

// 무동작 판정값(확인 시작)과 밤(주무시는 시간)은 가구의 생활 시간(F14)을 따른다.
// 정하지 않은 가구는 기본값(8시간, 22~7시)이다. 주무시는 동안 기기는 움직임이 없어도
// 본인 확인을 시작하지 않고, 일어나시는 시각이 되면 시간을 처음부터 다시 센다 (펌웨어 H14).
// 외출·부재 중에는 확인을 쉬고 끊김 알림(보호자·기관)도 보내지 않는다 (B14).

/// 본인 확인에서 여쭤보는 횟수 (5분 간격 3번)
const askLimit = 3;

/// 끊김 단계 (PRD D5·S5): 10분 끊김 표시, 1시간 보호자 알림, 6시간 기관
const offlineShown = Duration(minutes: 10);
const offlineGuardian = Duration(hours: 1);
const offlineAgency = Duration(hours: 6);

/// 서버 갱신이 이보다 늦으면 "서버 갱신 지연"을 함께 보인다 (I3 3절)
const statusStale = Duration(minutes: 3);

/// 온습도는 1분마다 온다. 이보다 오래됐으면 언제 값인지 함께 보인다 (센서 고장 등)
const envStale = Duration(minutes: 10);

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
  DateTime? installedAt,
  AlertRow? alert,
  LifeSettings settings = LifeSettings.defaults,
}) {
  return switch (h.status) {
    'emergency' || 'alert' => _alert(h, alert, now, testMode),
    'offline' => _offline(h, alert, now, testMode, installedAt, settings),
    'checking' => _checking(
      h,
      now,
      hours,
      askTimes,
      testMode,
      activityPending,
      installedAt,
    ),
    _ => _normal(
      h,
      now,
      hours,
      testMode,
      activityPending,
      installedAt,
      settings,
    ),
  };
}

String _alias(HouseholdRow h) => h.alias ?? '이름 없는 가구';

/// 가구 이름 아래 줄. 상태와 따로 알려야 하는 것을 함께 보인다 (I3 3절).
String _device(HouseholdRow h, DateTime now, bool testMode) => [
  h.deviceId ?? '등록된 기기 없음',
  // 정상 홈은 카드 안에 기준 시각과 시험 모드를 보인다
  if (h.status != 'normal' && h.statusAt != null) _checked(h, now),
  if (h.status != 'normal' && testMode) '시험 모드',
  if (h.statusAt != null && now.difference(h.statusAt!) > statusStale)
    '서버 갱신 지연',
  // 알림·비상 중에 끊겨도 상태는 알림이다. 끊긴 것을 따로 알린다 (I3 3절 상태 규칙)
  if ((h.status == 'emergency' || h.status == 'alert') &&
      (h.lastSeenAt == null || now.difference(h.lastSeenAt!) > offlineShown))
    '지금 기기 연결 끊김',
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
List<double?> hourlyBars(List<HourRow> hours, DateTime start, int n) {
  final byHour = {
    for (final h in hours.where((h) => h.covered))
      h.hour.toUtc(): h.motion.toDouble(),
  };
  return [for (var i = 0; i < n; i++) byHour[start.add(Duration(hours: i))]];
}

/// 그래프 설명. 비어 보이는 까닭(시험 모드·기록 없음)을 알린다 (A1 설계 5.3절).
String barsNote(
  List<HourRow> hours,
  DateTime start,
  List<double?> bars, {
  required bool pending,
  DateTime? installedAt,
}) {
  const base = '시간별 감지 횟수';
  if (pending) return '$base · 아직 집계 전';
  if (hours.any((h) => !h.hour.isBefore(start) && h.testN > 0)) {
    return '$base · 시험 모드 기록은 빼요';
  }
  // 지금 시간은 아직 모으는 중이라 기록 없음으로 세지 않는다
  if (!bars.take(bars.length - 1).contains(null)) return base;
  return installedAt != null && installedAt.isAfter(start)
      ? '$base · 옅은 칸은 등록 전이거나 기록 없음'
      : '$base · 옅은 칸은 기록 없음';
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

/// [now]가 든 시간의 정시. 한국은 UTC와 정시가 같다.
DateTime hourOf(DateTime now) {
  final u = now.toUtc();
  return DateTime.utc(u.year, u.month, u.day, u.hour);
}

NormalHome _normal(
  HouseholdRow h,
  DateTime now,
  List<HourRow> hours,
  bool testMode,
  bool activityPending,
  DateTime? installedAt,
  LifeSettings settings,
) {
  final lastMotion = h.lastMotionAt;
  final quiet = lastMotion == null ? null : now.difference(lastMotion);
  final threshold = settings.idleLimit;
  final sleep = spokenTime(settings.nightFrom);
  final wake = spokenTime(settings.nightTo);

  final start = kstDayStart(now);
  // 고리는 기기가 센 시간으로 채운다. 주무시는 동안은 세지 않고 일어나시는 시각부터
  // 다시 센다. 가운데 글자는 실제로 움직임이 없던 시간 그대로다.
  final night = !testMode && settings.isNightAt(now);
  final morning = settings.lastWake(now);
  final overnight =
      !testMode && !night && lastMotion != null && lastMotion.isBefore(morning);
  // 외출·부재가 끝나면 그때부터 다시 센다 (펌웨어 checkIdle). 외출 중에는 세지 않는다.
  final away = settings.isAway(now);
  final back = settings.lastAwayEnd(now);
  final awake = overnight ? morning : lastMotion;
  final afterAway =
      !night && awake != null && back != null && back.isAfter(awake);
  final from = afterAway ? back : awake;
  final counted = night || away || from == null
      ? Duration.zero
      : now.difference(from);
  // 주무실 때까지 확인 시작 시간이 차지 않으면 오늘은 확인을 시작하지 않는다
  final tooLate =
      from != null && !from.add(threshold).isBefore(settings.nextNight(now));
  final n = hourOf(now).difference(start).inHours + 1;
  final today = [
    for (final x in hours)
      if (!x.hour.isBefore(start)) x,
  ]..sort((a, b) => a.hour.compareTo(b.hour));
  final motion = hourlyBars(today, start, n);
  final byHour = {for (final x in today) x.hour.toUtc(): x};

  HourRow? peak;
  for (final x in today.where((x) => x.covered && x.motion > 0)) {
    if (peak == null || x.motion > peak.motion) peak = x;
  }

  final seen = h.lastSeenAt;
  final seenAgo = seen == null ? null : ago(seen, now);
  return NormalHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now, testMode),
    checkedAt: _checked(h, now),
    quietLabel: quiet == null ? '-' : span(quiet),
    quietFraction: quiet == null
        ? 0
        : (counted.inSeconds / threshold.inSeconds).clamp(0, 1),
    // 시험 모드면 실제 판정값 대신 시험 모드임을 보인다 (I3 7절 끝)
    thresholdLabel: testMode
        ? '시험 모드'
        : away
        ? '외출 중'
        : night
        ? '밤 시간'
        : afterAway
        ? '외출 포함'
        : overnight
        ? '밤 포함'
        : '/ ${span(threshold)}',
    lastMotionText: lastMotion == null
        ? '아직 움직임 기록이 없어요'
        : '${when(lastMotion, now)}에 움직임이 있었어요',
    lastSeenText: seenAgo == null
        ? '기기 소식을 기다리고 있어요'
        : seenAgo == '방금'
        ? '방금 기기 소식이 왔어요'
        : '$seenAgo에 기기 소식이 왔어요',
    env: EnvTrend(
      staleLabel:
          h.tempC != null &&
              h.envAt != null &&
              now.difference(h.envAt!) > envStale
          ? '${when(h.envAt!, now)} 값'
          : null,
      temperatureLabel: h.tempC == null
          ? '-'
          : '${h.tempC!.toStringAsFixed(1)}°C${h.envSimulated ? ' (시험)' : ''}',
      humidityLabel: h.humidity == null ? '-' : '${h.humidity!.round()}%',
      temperatures: [
        for (var i = 0; i < n; i++)
          byHour[start.add(Duration(hours: i))]?.tempAvg,
      ],
      humidities: [
        for (var i = 0; i < n; i++)
          byHour[start.add(Duration(hours: i))]?.humAvg,
      ],
    ),
    todayMotion: motion,
    todayAxis: _axis(start, n),
    motionNote: barsNote(
      today,
      start,
      motion,
      pending: activityPending,
      installedAt: installedAt,
    ),
    // 외출 중이면 기기는 확인하지 않는다 (B13). 시험 모드의 기기는 시각으로 밤을 정하지 않는다
    quietNote: away
        ? '외출 중이라 확인을 쉬어요'
        : testMode
        ? '시험 모드라 더 빨리 확인을 시작해요'
        : night
        ? '밤에는 쉬고 $wake부터 다시 세요'
        : counted >= threshold
        // 버튼을 눌렀거나, 알림을 닫았지만 기기는 아직 알림 상태일 수 있다.
        // 서버가 가르쳐 주지 않으므로 확인을 시작한다고 약속하지 않는다.
        ? '${span(threshold)}이 지났어요. 전화로 확인해 보세요'
        : tooLate
        ? '$sleep부터 쉬고 $wake부터 다시 세요'
        : afterAway
        ? '외출이 끝난 때부터 ${span(threshold)}이 되면 확인을 시작해요'
        : overnight
        ? '$wake부터 ${span(threshold)}이 되면 확인을 시작해요'
        : '${span(threshold)}이 되면 확인을 시작해요',
    insight: activityPending
        ? '움직임 기록은 아직 집계 전이에요'
        : peak == null && today.any((x) => x.testN > 0)
        ? '시험 모드라 오늘 움직임을 그래프에 넣지 않았어요'
        : peak == null && today.any((x) => x.covered)
        ? '오늘 기록된 시간에는 움직임이 없었어요'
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
  bool testMode,
  bool activityPending,
  DateTime? installedAt,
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

  final end = hourOf(now);
  final start = end.subtract(const Duration(hours: checkingHours - 1));
  final motion = hourlyBars(hours, start, checkingHours);
  var quietFrom = checkingHours;
  if (lastMotion != null) {
    final i = lastMotion.toUtc().difference(start).inHours + 1;
    quietFrom = i.clamp(0, checkingHours);
  }
  return CheckingHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now, testMode),
    elapsedLabel: quiet == null ? '-' : span(quiet),
    elapsedCaption: '${span(now.difference(started))}째',
    headline: '가족 목소리로 여쭤보는 중이에요',
    sinceText: lastMotion == null
        ? '움직임 기록이 없어요'
        : !lastMotion.isBefore(started)
        // 움직여도 버튼을 누르기 전에는 확인이 끝나지 않는다
        ? '여쭤보는 중 ${when(lastMotion, now)}에 움직임이 있었어요'
        : '${when(lastMotion, now)} 이후 움직임이 없어요',
    attempts: attempts,
    note:
        '버튼을 누르시면 바로 정상으로 돌아가요. '
        '$askLimit번 모두 대답이 없으면 알림을 보내요.',
    motion: motion,
    quietFrom: quietFrom,
    axis: _axis(start, checkingHours),
    motionNote: barsNote(
      hours,
      start,
      motion,
      pending: activityPending,
      installedAt: installedAt,
    ),
    quietBadge: quiet == null ? '기록 없음' : span(quiet),
  );
}

/// [alert]는 외출·부재가 끼었을 때만 받는, 이 끊김으로 이미 만든 알림이다. 서버는 끊김마다 알림을
/// 한 번만 만들므로, 외출 전에 갔으면 외출이 끝나도 다시 가지 않는다 (B14 6절).
OfflineHome _offline(
  HouseholdRow h,
  AlertRow? alert,
  DateTime now,
  bool testMode,
  DateTime? installedAt,
  LifeSettings settings,
) {
  // 이 가구에 연결하기 전의 소식은 이 가구 것이 아니다. 서버도 연결한 시각부터 센다
  // (B5 `greatest(last_seen_at, valid_from)`).
  final last = h.lastSeenAt;
  final before =
      last != null && installedAt != null && last.isBefore(installedAt);
  final seen = before ? installedAt : last;
  final everSeen = last != null && !before;
  final gone = seen == null ? null : now.difference(seen);

  // 보호자·기관 알림까지의 시간은 부재가 끝난 때부터 센다 (B14 6절)
  final back = settings.lastAwayEnd(now);
  final counted = seen != null && back != null && back.isAfter(seen)
      ? back
      : seen;

  String clock(Duration d) =>
      '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';

  EscalationStep step(String label, Duration after, {DateTime? from}) {
    final at = (from ?? seen!).add(after);
    final done = !now.isBefore(at);
    return EscalationStep(
      label: label,
      time: done ? when(at, now) : '${when(at, now)} 예정',
      done: done,
    );
  }

  EscalationStep guardianStep() => alert == null
      ? step('1시간 · 보호자 알림', offlineGuardian, from: counted)
      : EscalationStep(
          label: '1시간 · 보호자 알림',
          time: when(alert.createdAt, now),
          done: true,
        );

  // 6시간 단계는 이 끊김의 알림이 실제로 어디까지 갔는지로 정한다.
  // 닫은 알림은 기관으로 가지 않고, 방문을 요청하면 6시간 전에도 간다 (I3 5절).
  EscalationStep agencyStep() {
    if (h.staffCount == 0) {
      return step('6시간 · 아직 기관에 연결되지 않음', offlineAgency, from: counted);
    }
    final current = h.openAlertOccurredAt == last;
    if (current && h.openAlertStage == 'agency' || alert?.stage == 'agency') {
      return const EscalationStep(
        label: '6시간 · 기관에도 표시',
        time: '표시됨',
        done: true,
      );
    }
    // 1시간 알림은 1분 작업이 만들므로 조금 기다렸다가 닫힌 것으로 본다
    if (alert?.state == 'closed' ||
        h.openAlertCount == 0 &&
            now.difference(counted!) >
                offlineGuardian + const Duration(minutes: 3)) {
      return const EscalationStep(
        label: '알림을 닫아 기관에는 알리지 않아요',
        time: '',
        done: false,
      );
    }
    final at = counted!.add(offlineAgency);
    return EscalationStep(
      label: '6시간 · 기관에도 표시',
      time: '${when(at, now)} 예정',
      done: false,
    );
  }

  final envAt = h.envAt;
  final t = h.tempC;
  return OfflineHome(
    householdId: h.householdId,
    alias: _alias(h),
    deviceLabel: _device(h, now, testMode),
    offlineLabel: gone == null ? '-' : clock(gone),
    offlineFraction: gone == null
        ? 1
        : (gone.inSeconds / offlineAgency.inSeconds).clamp(0, 1),
    title: h.deviceId == null
        ? '기기 없음'
        : everSeen
        ? '연결 끊김'
        : '아직 수신 없음',
    everSeen: everSeen,
    sinceText: before
        ? '${when(installedAt, now)}에 연결한 뒤 기기 소식이 없어요'
        : seen != null
        ? '${when(seen, now)} 이후 기기 소식이 없어요'
        : h.deviceId == null
        ? '등록된 기기가 없어요'
        : '아직 기기 소식을 받은 적이 없어요',
    // 본인 확인 중에 끊겼으면 함께 보인다 (I3 3절 "확인 중 끊김")
    note: h.deviceId == null
        ? '기기를 등록하면 여기에서 안부를 볼 수 있어요'
        : !everSeen
        ? '기기를 켜고 와이파이에 연결해 주세요'
        : h.checkStartedAt == null
        ? '끊긴 동안은 움직임을 알 수 없어요'
        : '확인 중 끊김 · 어르신께 여쭤보던 중에 끊겼어요',
    escalation: seen == null
        ? const []
        : settings.isAway(now)
        // 외출 중에는 보호자·기관 알림을 새로 보내지 않는다 (B14). 이미 간 것은 그대로 보인다.
        ? [
            step('10분 · 끊김 표시', offlineShown),
            if (alert != null) guardianStep(),
            if (alert?.stage == 'agency') agencyStep(),
            EscalationStep(
              label: alert == null
                  ? '외출 중이라 보호자·기관 알림은 쉬어요'
                  : '외출 중이라 새 알림은 쉬어요',
              time: '${when(settings.awayUntil!, now)}까지',
              done: false,
            ),
          ]
        : [step('10분 · 끊김 표시', offlineShown), guardianStep(), agencyStep()],
    checklist: [
      if (everSeen) '어르신께 전화해 보세요',
      if (h.deviceId != null) ...['기기 플러그가 꽂혀 있나요?', '집 와이파이 공유기가 켜져 있나요?'],
      if (everSeen) '정전은 아니었나요?',
    ],
    lastRecord: LastRecord(
      timeLabel: h.lastMotionAt == null
          ? '움직임 기록 없음'
          : '${when(h.lastMotionAt!, now)} 움직임',
      envText: t == null
          ? '온습도 기록 없음'
          : '실내 ${t.toStringAsFixed(1)}°C${h.envSimulated ? ' (시험)' : ''}'
                '${h.humidity == null ? '' : ' · 습도 ${h.humidity!.round()}%'}'
                '${envAt == null ? '' : ' · ${when(envAt, now)} 값'}',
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

AlertHome _alert(HouseholdRow h, AlertRow? a, DateTime now, bool testMode) {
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
        _ => '알림이 있어요',
      };
  final description =
      live?.$2 ??
      switch (kind) {
        'emergency' =>
          '어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. '
              '${h.staffCount == 0 ? '아직 기관에 연결되지 않아 보호자에게만 알렸어요.' : '기관에도 같이 알렸어요.'}',
        'no_response' => '오랫동안 움직임이 없어 가족 목소리로 여쭤봤지만 대답이 없었어요.',
        _ => '알림 내용을 확인해 주세요.',
      };

  // 알림 뒤에 버튼을 누르셨으면 보호자가 가장 먼저 알아야 한다 (알림 상세와 같게)
  final late = kind == 'no_response' ? a?.last('check_ok_late') : null;
  final answered = late == null
      ? ''
      : ' ${when(late.createdAt, now)}에 늦게 버튼을 누르셨어요.';

  // 상황이 바뀌었을 수 있으므로 알림 뒤에 받은 값을 함께 보인다
  final t = h.tempC;
  final envAt = h.envAt;
  final reading =
      a != null && kind.startsWith('temp') && t != null && envAt != null
      ? ' ${when(envAt, now)}에 잰 온도는 ${t.toStringAsFixed(1)}°C'
            '${h.envSimulated ? ' (시험)' : ''}예요.'
      : '';
  final moved = h.lastMotionAt;
  final movedAfter =
      a != null &&
          kind == 'no_response' &&
          moved != null &&
          moved.isAfter(a.shownAt)
      ? ' 알림 뒤 ${when(moved, now)}에 움직임이 있었어요.'
      : '';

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
    deviceLabel: _device(h, now, testMode),
    emergency: emergency,
    alertId: a?.id ?? h.openAlertId ?? '',
    title: '$test$title',
    time: a == null ? '' : when(a.shownAt, now),
    description: '$description$reading$movedAfter$answered',
    progressText: parts.isEmpty ? '알림 탭에서 확인해 주세요' : parts.join(' · '),
    acknowledged: a != null && a.state != 'open',
  );
}
