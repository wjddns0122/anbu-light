/// 서버 값(`alert_rows.dart`)을 알림 화면(F4)의 글자로 바꾼다.
/// 서버는 원값만 주고 "2분 전" 같은 글은 앱이 만든다 (I3 1절 2번).
/// 시각은 Asia/Seoul로 보인다. 한국은 일광 절약 시간이 없어 UTC+9로 고정한다.
library;

import '../../../core/domain/household_status.dart';
import '../domain/alert_models.dart';
import 'alert_rows.dart';

/// 보호자가 확인하지 않으면 기관으로 넘어가는 시간 (B4, PRD S2-1)
const guardianWindow = Duration(minutes: 30);

/// 알림 목록의 확인 시간 그래프 기간 (C1)
const statsDays = 30;

DateTime kst(DateTime t) => t.toUtc().add(const Duration(hours: 9));

String _two(int n) => n.toString().padLeft(2, '0');

/// 09:30
String hm(DateTime t) {
  final k = kst(t);
  return '${_two(k.hour)}:${_two(k.minute)}';
}

/// 09:30:12
String hms(DateTime t) => '${hm(t)}:${_two(kst(t).second)}';

/// 12.29
String md(DateTime t) {
  final k = kst(t);
  return '${_two(k.month)}.${_two(k.day)}';
}

/// [ref]와 같은 날이면 "09:30", 다른 날이면 "12.19 09:30". 어제 일을 오늘로 읽지 않게 한다.
String when(DateTime t, DateTime ref, {bool seconds = false}) {
  final time = seconds ? hms(t) : hm(t);
  return md(t) == md(ref) ? time : '${md(t)} $time';
}

/// 3분, 1시간 5분, 2일
String span(Duration d) {
  final m = d.inMinutes < 0 ? 0 : d.inMinutes;
  if (m < 60) return '$m분';
  if (m < 60 * 24) {
    final rest = m % 60;
    return rest == 0 ? '${m ~/ 60}시간' : '${m ~/ 60}시간 $rest분';
  }
  return '${m ~/ (60 * 24)}일';
}

/// 방금, 3분 전
String ago(DateTime t, DateTime now) {
  final d = now.difference(t);
  return d.inMinutes < 1 ? '방금' : '${span(d)} 전';
}

String kindLabel(String kind) => switch (kind) {
  'emergency' => '비상 버튼',
  'no_response' => '대답 없음',
  'temp_high' => '실내 온도 높음',
  'temp_low' => '실내 온도 낮음',
  'offline' => '연결 끊김',
  _ => '알림',
};

String reasonLabel(String? reason) => switch (reason) {
  'normal' => '정상',
  'outing' => '외출',
  'hospital' => '병원',
  'ems' => '119 이송',
  'device_issue' => '기기 문제',
  'false_alarm' => '오작동',
  _ => '닫힘',
};

CloseReason closeReasonOf(String? reason) => CloseReason.values.firstWhere(
  (r) => r.dbValue == reason,
  orElse: () => CloseReason.normal,
);

AlertState alertStateOf(String state) => AlertState.values.firstWhere(
  (s) => s.dbValue == state,
  orElse: () => AlertState.open,
);

/// 처리한 사람 이름 (I3 5절)
String actorName(ActionRow a) {
  if (!a.isMember) return '시스템';
  if (a.memberId == null) return '삭제된 사용자';
  if (!a.memberLoaded) return '이전 구성원';
  final name = a.displayName?.trim();
  final named = name != null && name.isNotEmpty;
  // 담당자의 처리는 "담당자"를 붙여 보호자와 가른다 (I3 5절 "담당자 확인")
  if (a.role == 'staff') return named ? '담당자 $name' : '담당자';
  return named ? name : '보호자';
}

/// 이름 뒤 주격 조사: "보호자2가", "보람이", "보호자1이"
String subj(String name) {
  if (name.isEmpty) return name;
  final c = name.codeUnitAt(name.length - 1);
  bool batchim;
  if (c >= 0xAC00 && c <= 0xD7A3) {
    batchim = (c - 0xAC00) % 28 != 0;
  } else if (c >= 0x30 && c <= 0x39) {
    // 영·일·삼·육·칠·팔은 받침이 있다
    batchim = '013678'.contains(String.fromCharCode(c));
  } else {
    batchim = false;
  }
  return '$name${batchim ? '이' : '가'}';
}

/// "보호자2가 09:41에 확인했어요". 확인하지 않고 방문을 요청하거나 닫을 수도 있다.
String responded(ActionRow r, DateTime now) {
  final did = switch (r.type) {
    'visit_requested' => '방문을 요청했어요',
    'closed' => '알림을 닫았어요',
    _ => '확인했어요',
  };
  return '${subj(actorName(r))} ${when(r.createdAt, now)}에 $did';
}

/// 온도·끊김 알림의 제목과 설명. 상황이 끝났으면(다시 연결, 온도 정상, 닫힘)
/// 이어지는 것처럼 쓰지 않는다 (I3 5절 "다시 연결").
(String, String) situation(AlertRow a, DateTime now) {
  final closed = a.state == 'closed';
  if (a.kind == 'offline') {
    final since = a.occurredAt == null ? '' : '${when(a.occurredAt!, now)} 이후 ';
    // 본인 확인 중에 끊겼으면 함께 알린다 (I3 5절 "확인 중 끊김")
    final checking = a.checkStartedAt == null ? '' : ' 어르신께 여쭤보던 중에 끊겼어요.';
    final back = a.last('reconnected');
    if (back != null) {
      return (
        '기기가 다시 연결됐어요',
        '$since끊겼다가 ${when(back.createdAt, now)}에 다시 연결됐어요.$checking',
      );
    }
    return (
      closed ? '기기 소식이 없었어요' : '기기 소식이 없어요',
      '$since기기에서 소식이 오지 ${closed ? '않았어요' : '않아요'}.$checking',
    );
  }
  final level = a.kind == 'temp_high' ? '높' : '낮';
  final normal = a.last('temp_normal');
  if (normal != null) {
    return (
      '실내 온도가 $level았어요',
      '${when(normal.createdAt, now)}에 온도가 정상으로 돌아왔어요.',
    );
  }
  return closed
      ? ('실내 온도가 $level았어요', '실내 온도가 $level은 상태가 이어졌어요.')
      : ('실내 온도가 $level아요', '실내 온도가 $level은 상태가 이어져 알림이 왔어요.');
}

String _alias(AlertRow a) => a.alias ?? '이름 없는 가구';

String _test(AlertRow a) => a.testMode ? '[시험] ' : '';

/// C1 목록과 확인 시간 그래프
/// [unstaffed]는 담당자가 없는 가구 ID (I3 3절 "기관 연결")
AlertList presentList(
  List<AlertRow> rows,
  DateTime now, {
  Set<String> unstaffed = const {},
}) {
  // 급한 순서(PRD 8장: 비상 → 무응답·온도 → 끊김), 같으면 최근 것 먼저
  int rank(AlertRow a) => switch (a.kind) {
    'emergency' => 1,
    'offline' => 3,
    _ => 2,
  };
  final open = rows.where((a) => a.state != 'closed').toList()
    ..sort((x, y) {
      final r = rank(x).compareTo(rank(y));
      return r != 0 ? r : y.createdAt.compareTo(x.createdAt);
    });
  final ongoing = [
    for (final a in open)
      OngoingAlert(
        id: a.id,
        householdId: a.householdId,
        alias: '${_test(a)}${_alias(a)}',
        time: when(a.shownAt, now),
        statusText: _ongoingText(
          a,
          now,
          staffed: !unstaffed.contains(a.householdId),
        ),
        status: a.kind == 'emergency'
            ? HouseholdStatus.emergency
            : HouseholdStatus.alert,
      ),
  ];
  final since = now.subtract(const Duration(days: statsDays));
  final past = [
    for (final a in rows.where(
      (a) => a.state == 'closed' && a.closedAt!.isAfter(since),
    ))
      PastAlert(
        id: a.id,
        title:
            '${_test(a)}${kindLabel(a.kind)} → ${reasonLabel(a.closeReason)}',
        subtitle:
            '${_alias(a)} · ${md(a.shownAt)} · '
            '${span(a.closedAt!.difference(a.createdAt))} 만에 닫음',
        reason: closeReasonOf(a.closeReason),
      ),
  ];
  final (average, bars) = _responseStats(rows, now);
  return AlertList(
    responseAverage: average,
    responseBars: bars,
    ongoing: ongoing,
    past: past,
  );
}

String _ongoingText(AlertRow a, DateTime now, {required bool staffed}) {
  final parts = <String>[kindLabel(a.kind)];
  final ack = a.firstAcknowledged;
  if (ack != null) {
    parts.add('${subj(actorName(ack))} ${when(ack.createdAt, now)}에 확인');
  }
  if (a.last('reconnected') != null) parts.add('다시 연결됨');
  if (a.last('temp_normal') != null) parts.add('온도 정상');
  parts.add(switch (a.state) {
    'visit_requested' => '방문 요청함',
    'acknowledged' => '처리 중',
    _ => a.stage == 'agency' && staffed ? '기관에도 알림' : '확인 전',
  });
  return parts.join(' · ');
}

/// 최근 30일, 시험 알림을 뺀 보호자 확인까지 걸린 분 (I3 1절 7번, 5절).
/// 그래프는 날마다 평균, 알림이 없던 날은 null.
(String, List<double?>) _responseStats(List<AlertRow> rows, DateTime now) {
  final today = kst(now);
  final todayStart = DateTime.utc(today.year, today.month, today.day);
  final sums = List<double>.filled(statsDays, 0);
  final counts = List<int>.filled(statsDays, 0);
  var total = 0.0;
  var n = 0;
  for (final a in rows) {
    if (a.testMode) continue;
    // 보호자 확인 시간이다. 담당자·역할을 알 수 없는 사람의 처리는 넣지 않는다 (I3 5절)
    final first = a.firstGuardianResponse;
    if (first == null) continue;
    final k = kst(a.createdAt);
    final day = DateTime.utc(k.year, k.month, k.day);
    final index = statsDays - 1 - todayStart.difference(day).inDays;
    if (index < 0 || index >= statsDays) continue;
    final minutes = first.createdAt.difference(a.createdAt).inSeconds / 60;
    sums[index] += minutes;
    counts[index]++;
    total += minutes;
    n++;
  }
  final bars = [
    for (var i = 0; i < statsDays; i++)
      counts[i] == 0 ? null : (sums[i] / counts[i]).roundToDouble(),
  ];
  return (n == 0 ? '기록 없음' : '평균 ${(total / n).round()}분', bars);
}

/// 알림 상세 (B5·B6, 온도·끊김)
AlertDetail presentDetail(
  AlertRow a, {
  required DateTime now,
  DeviceNow? device,
  List<HourMotion> hours = const [],
  bool staffed = true,
}) {
  final state = alertStateOf(a.state);
  return switch (a.kind) {
    'emergency' => _emergency(a, now, device, state, staffed),
    'no_response' => _noResponse(a, now, device, hours, state, staffed),
    _ => _info(a, now, device, state, staffed),
  };
}

EnvNow? _env(DeviceNow? d, DateTime now) {
  if (d == null || d.envAt == null) return null;
  return EnvNow(
    receivedAt: '${when(d.envAt!, now, seconds: true)} 수신',
    temperature: d.tempC == null
        ? '-'
        : '${d.tempC!.toStringAsFixed(1)}°C${d.envSimulated ? ' (시험)' : ''}',
    humidity: d.humidity == null ? '-' : '${d.humidity!.round()}%',
    motionAgo: d.lastMotionAt == null ? '기록 없음' : ago(d.lastMotionAt!, now),
  );
}

/// 와이파이가 끊겼다 이어지면 지난 일이 늦게 온다. 언제 받았는지 알린다.
String _arrivedLate(AlertRow a, DateTime now) =>
    a.createdAt.difference(a.shownAt) > const Duration(minutes: 5)
    ? ' 기기 소식은 ${when(a.createdAt, now)}에 늦게 도착했어요.'
    : '';

EmergencyAlert _emergency(
  AlertRow a,
  DateTime now,
  DeviceNow? d,
  AlertState state,
  bool staffed,
) {
  // 닫힌 알림은 닫을 때까지 걸린 시간에서 멈춘다
  final elapsed = (a.closedAt ?? now).difference(a.shownAt);
  final ack = a.firstHumanResponse;
  return EmergencyAlert(
    id: a.id,
    householdId: a.householdId,
    alias: _alias(a),
    visit: visitOf(a, now),
    title: '${_test(a)}비상 버튼을 눌렀어요',
    time: when(a.shownAt, now),
    description:
        '${_alias(a)} · 어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. 기기에서는 취소할 수 없어요.'
        '${_arrivedLate(a, now)}',
    elapsedLabel: span(elapsed),
    elapsedFraction: (elapsed.inSeconds / guardianWindow.inSeconds).clamp(0, 1),
    escalationTitle: staffed ? '기관에도 바로 표시됐어요' : '아직 기관에 연결되지 않았어요',
    escalationNote:
        '${staffed ? '비상은 기다리지 않고 보호자와 기관에 같이 알려요.' : '이 알림은 보호자에게만 보여요.'} '
        '${ack == null ? '아직 아무도 확인하지 않았어요.' : '${responded(ack, now)}.'}',
    timeline: timeline(a, now, seconds: true, staffed: staffed),
    env:
        _env(d, now) ??
        const EnvNow(
          receivedAt: '받은 기록 없음',
          temperature: '-',
          humidity: '-',
          motionAgo: '-',
        ),
    state: state,
    staffed: staffed,
  );
}

NoResponseAlert _noResponse(
  AlertRow a,
  DateTime now,
  DeviceNow? d,
  List<HourMotion> hours,
  AlertState state,
  bool staffed,
) {
  // 지금 상태는 기기 값으로, 알림 설명은 알림을 만들 때의 값으로 (I3 7절)
  // 닫힌 알림은 지금 움직임이 아니라 알림 때의 값만 쓴다
  final closed = a.state == 'closed';
  final lastMotion = closed
      ? a.lastMotionAt
      : d?.lastMotionAt ?? a.lastMotionAt;
  final atAlert = a.lastMotionAt ?? lastMotion;
  final quiet = atAlert == null || atAlert.isAfter(a.shownAt)
      ? null
      : a.shownAt.difference(atAlert);
  final movedAfter = lastMotion != null && lastMotion.isAfter(a.shownAt);
  final deadline = a.createdAt.add(guardianWindow);
  final remaining = deadline.difference(now);
  final ack = a.firstHumanResponse;

  const unlinked = '아직 기관에 연결되지 않아 보호자만 볼 수 있어요.';
  final String deadlineTitle;
  final String deadlineNote;
  final String remainingLabel;
  final double remainingFraction;
  if (ack != null) {
    deadlineTitle = responded(ack, now);
    // 이미 기관으로 넘어간 뒤의 확인이나 담당자의 확인이면 "넘어가지 않는다"가 틀린 말이다
    deadlineNote = closed
        ? '처리가 끝난 알림이에요.'
        : !staffed
        ? unlinked
        : a.stage == 'agency' || ack.role == 'staff'
        ? '기관 담당자도 이 알림을 보고 있어요.'
        : '기관 담당자에게 넘어가지 않아요.';
    remainingLabel = '확인';
    remainingFraction = 0;
  } else if (a.stage == 'agency' || remaining.isNegative) {
    deadlineTitle = staffed ? '기관 담당자에게 넘어갔어요' : '30분 동안 확인이 없었어요';
    deadlineNote = staffed ? '30분 동안 확인이 없어 기관에도 알렸어요.' : unlinked;
    remainingLabel = '0분';
    remainingFraction = 0;
  } else {
    deadlineTitle = '보호자 확인 마감 ${when(deadline, now)}';
    deadlineNote = staffed ? '확인이 없으면 기관 담당자에게 넘어가요.' : unlinked;
    remainingLabel = span(remaining);
    remainingFraction = (remaining.inSeconds / guardianWindow.inSeconds).clamp(
      0,
      1,
    );
  }

  // 최근 24시간(닫힌 알림은 닫을 때까지)의 시간별 움직임 (A1). 기록이 없는 시간은 null.
  final u = (a.closedAt ?? now).toUtc();
  final end = DateTime.utc(u.year, u.month, u.day, u.hour);
  final start = end.subtract(const Duration(hours: 23));
  final byHour = {for (final h in hours) h.hour.toUtc(): h.motion?.toDouble()};
  final motion = [
    for (var i = 0; i < 24; i++) byHour[start.add(Duration(hours: i))],
  ];
  var quietFrom = 24;
  if (lastMotion != null) {
    final i = lastMotion.toUtc().difference(start).inHours + 1;
    quietFrom = i.clamp(0, 24);
  }
  final axis = [
    for (var i = 0; i < 24; i += 6)
      '${kst(start.add(Duration(hours: i))).hour}시',
    closed ? '닫음' : '지금',
  ];

  // 알림 뒤에 버튼을 누르셨으면 보호자가 가장 먼저 알아야 한다
  final late = a.last('check_ok_late');
  final answered = late == null
      ? ''
      : ' ${when(late.createdAt, now)}에 늦게 버튼을 누르셨어요.';

  return NoResponseAlert(
    id: a.id,
    householdId: a.householdId,
    alias: _alias(a),
    visit: visitOf(a, now),
    title: '${_test(a)}대답 없음',
    time: when(a.shownAt, now),
    description:
        '${_alias(a)} · ${quiet == null ? '오랫동안' : '${span(quiet)} 동안'} '
        '움직임이 없어 가족 목소리로 여쭤봤지만 대답이 없었어요.$answered'
        '${_arrivedLate(a, now)}',
    deadlineTitle: deadlineTitle,
    deadlineNote: deadlineNote,
    remainingLabel: remainingLabel,
    remainingFraction: remainingFraction,
    motion: motion,
    quietFrom: quietFrom,
    axis: axis,
    quietNote: lastMotion == null
        ? '움직임 기록이 없어요'
        : closed && quiet != null
        ? '${when(lastMotion, now)}부터 알림까지 ${span(quiet)} 움직임 없음'
        : movedAfter
        ? '알림 뒤 ${when(lastMotion, now)}에 움직임이 있었어요'
        : '${when(lastMotion, now)} 이후 ${span(now.difference(lastMotion))} 움직임 없음',
    state: state,
    staffed: staffed,
  );
}

InfoAlert _info(
  AlertRow a,
  DateTime now,
  DeviceNow? d,
  AlertState state,
  bool staffed,
) {
  final known = const {'offline', 'temp_high', 'temp_low'}.contains(a.kind);
  final (title, text) = known ? situation(a, now) : ('알림', '알림 내용을 확인해 주세요.');
  final guide = switch (a.kind) {
    'offline' => '기기 전원 플러그와 집 와이파이를 확인해 주세요.',
    'temp_high' => '어르신께 전화해 환기·냉방과 물 드시기를 권해 주세요.',
    'temp_low' => '어르신께 전화해 난방을 확인해 주세요.',
    _ => '어르신께 전화해 보세요.',
  };
  final over = a.last('reconnected') != null || a.last('temp_normal') != null;
  // 서버는 아무도 처리하지 않은(open) 알림만 저절로 닫는다. 끊김은 보호자 단계일 때만이다
  // (I3 5절 "다시 연결"). 6시간이 지나 기관 단계가 되면 사람이 닫아야 한다.
  final until = a.kind == 'offline' ? '다시 연결되면' : '온도가 돌아오면';
  final fullGuide = switch (a.state) {
    'closed' => '처리가 끝난 알림이에요. 아래 처리 기록을 봐 주세요.',
    _ when over => '어르신이 괜찮으신지 확인한 뒤 "알림 닫기"로 닫아 주세요.',
    'open' when a.kind == 'offline' && a.stage == 'agency' =>
      '$guide 오래 끊긴 알림이라 저절로 닫히지 않아요. 상황이 끝나면 "알림 닫기"로 닫아 주세요.',
    'open' => '$guide 아무도 확인하지 않았으면 $until 알림이 저절로 닫혀요.',
    _ => '$guide 확인한 알림은 저절로 닫히지 않아요. 상황이 끝나면 "알림 닫기"로 닫아 주세요.',
  };
  return InfoAlert(
    kind: a.kind == 'offline' ? InfoKind.offline : InfoKind.temperature,
    id: a.id,
    householdId: a.householdId,
    alias: _alias(a),
    visit: visitOf(a, now),
    title: '${_test(a)}$title',
    time: when(a.shownAt, now),
    description: '${_alias(a)} · $text',
    guide: fullGuide,
    timeline: timeline(a, now, staffed: staffed),
    env: _env(d, now),
    state: state,
    staffed: staffed,
  );
}

/// 처리 기록 (I3 5절 `alert_actions.type`)
List<TimelineEntry> timeline(
  AlertRow a,
  DateTime now, {
  bool seconds = false,
  bool staffed = true,
}) {
  String t(DateTime x) => when(x, now, seconds: seconds);
  final entries = <TimelineEntry>[
    if (a.lastMotionAt != null)
      TimelineEntry(
        time: t(a.lastMotionAt!),
        label: '마지막 움직임',
        tone: TimelineTone.motion,
      ),
    if (a.checkStartedAt != null && a.kind == 'no_response')
      TimelineEntry(
        time: t(a.checkStartedAt!),
        label: '움직임이 없어 여쭤보기 시작',
        tone: TimelineTone.neutral,
      ),
    TimelineEntry(
      time: t(a.shownAt),
      label: switch (a.kind) {
        'emergency' => '비상 버튼 3초',
        'no_response' => '대답 없음',
        'offline' => '마지막으로 기기 소식 받음',
        _ => kindLabel(a.kind),
      },
      tone: a.kind == 'emergency'
          ? TimelineTone.emergency
          : TimelineTone.neutral,
    ),
  ];
  final firstResponse = a.firstHumanResponse;
  for (final x in a.actions) {
    final (label, tone, detail) = switch (x.type) {
      'notified_guardian' => ('보호자에게 알림', TimelineTone.neutral, null),
      'notified_agency' => (
        staffed ? '기관에 알림' : '기관 단계 · 아직 연결된 기관이 없음',
        a.kind == 'emergency' ? TimelineTone.emergency : TimelineTone.neutral,
        null,
      ),
      'acknowledged' => (
        '${actorName(x)} 확인',
        TimelineTone.acknowledged,
        identical(x, firstResponse)
            ? '${span(x.createdAt.difference(a.createdAt))} 만에'
            : null,
      ),
      'visit_requested' => (
        '${actorName(x)} 방문 요청',
        TimelineTone.acknowledged,
        null,
      ),
      'closed' => (
        x.isMember
            ? '${actorName(x)} 알림 닫음 · ${reasonLabel(a.closeReason)}'
            : '자동으로 닫힘 · ${reasonLabel(a.closeReason)}',
        TimelineTone.closed,
        null,
      ),
      'visit_result' => (
        '${actorName(x)} 방문 결과 입력',
        TimelineTone.neutral,
        null,
      ),
      'emergency_repeated' => ('비상 버튼 다시 누름', TimelineTone.emergency, null),
      'temp_normal' => ('온도가 정상으로 돌아옴', TimelineTone.neutral, null),
      'check_ok_late' => ('늦게 버튼을 누름', TimelineTone.acknowledged, null),
      'reconnected' => ('기기 다시 연결됨', TimelineTone.neutral, null),
      _ => (x.type, TimelineTone.neutral, null),
    };
    entries.add(
      TimelineEntry(
        time: t(x.createdAt),
        label: label,
        tone: tone,
        detail: detail,
      ),
    );
  }
  if (a.state != 'closed' && firstResponse == null) {
    entries.add(
      TimelineEntry(time: t(now), label: '확인 대기 중', tone: TimelineTone.neutral),
    );
  }
  return entries;
}

VisitResult? visitOf(AlertRow a, DateTime now) {
  final v = a.visit;
  if (v == null) return null;
  final by = v.displayName?.trim() ?? '';
  return VisitResult(
    visitedAt: when(v.visitedAt, now),
    metWith: switch (v.metWith) {
      'self' => '어르신을 만났어요',
      'family' => '가족을 만났어요',
      'neighbor' => '이웃을 만났어요',
      'none' => '아무도 만나지 못했어요',
      _ => '-',
    },
    reason: reasonLabel(v.reason),
    by: by.isEmpty ? '기관 담당자' : by,
    memo: v.memo,
  );
}

/// B8 처리 완료
ClosedAlert presentClosed(AlertRow a, {bool staffed = true, DateTime? now}) {
  final first = a.firstHumanResponse;
  ActionRow? closer;
  for (final x in a.actions) {
    if (x.type == 'closed') closer = x;
  }
  final k = kst(a.closedAt ?? a.createdAt);
  return ClosedAlert(
    id: a.id,
    summary:
        '${_test(a)}${_alias(a)} · ${kindLabel(a.kind)} · '
        '${reasonLabel(a.closeReason)}',
    stats: [
      ClosedStat(
        '알림 → 확인',
        first == null ? '-' : span(first.createdAt.difference(a.createdAt)),
      ),
      ClosedStat(
        '알림 → 닫음',
        a.closedAt == null ? '-' : span(a.closedAt!.difference(a.createdAt)),
      ),
      ClosedStat('닫은 사람', closer == null ? '-' : actorName(closer)),
    ],
    date: '${k.month}월 ${k.day}일',
    log: timeline(a, a.closedAt ?? a.createdAt, staffed: staffed),
    visit: visitOf(a, now ?? DateTime.now()),
  );
}
