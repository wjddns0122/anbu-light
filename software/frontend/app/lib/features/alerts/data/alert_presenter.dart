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

String _alias(AlertRow a) => a.alias ?? '이름 없는 가구';

String _test(AlertRow a) => a.testMode ? '[시험] ' : '';

/// C1 목록과 확인 시간 그래프
AlertList presentList(List<AlertRow> rows, DateTime now) {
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
        alias: '${_test(a)}${_alias(a)}',
        time: hm(a.shownAt),
        statusText: _ongoingText(a),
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

String _ongoingText(AlertRow a) {
  final parts = <String>[kindLabel(a.kind)];
  final ack = a.firstAcknowledged;
  if (ack != null) {
    parts.add('${subj(actorName(ack))} ${hm(ack.createdAt)}에 확인');
  }
  parts.add(switch (a.state) {
    'visit_requested' => '방문 요청함',
    'acknowledged' => '처리 중',
    _ => a.stage == 'agency' ? '기관에도 알림' : '확인 전',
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
}) {
  final state = alertStateOf(a.state);
  return switch (a.kind) {
    'emergency' => _emergency(a, now, device, state),
    'no_response' => _noResponse(a, now, device, hours, state),
    _ => _info(a, now, device, state),
  };
}

EnvNow? _env(DeviceNow? d, DateTime now) {
  if (d == null || d.envAt == null) return null;
  return EnvNow(
    receivedAt: '${hms(d.envAt!)} 수신',
    temperature: d.tempC == null ? '-' : '${d.tempC!.toStringAsFixed(1)}°C',
    humidity: d.humidity == null ? '-' : '${d.humidity!.round()}%',
    motionAgo: d.lastMotionAt == null ? '기록 없음' : ago(d.lastMotionAt!, now),
  );
}

EmergencyAlert _emergency(
  AlertRow a,
  DateTime now,
  DeviceNow? d,
  AlertState state,
) {
  final elapsed = now.difference(a.createdAt);
  final ack = a.firstAcknowledged;
  return EmergencyAlert(
    id: a.id,
    title: '${_test(a)}비상 버튼을 눌렀어요',
    time: hm(a.shownAt),
    description: '${_alias(a)} · 어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. 기기에서는 취소할 수 없어요.',
    elapsedLabel: span(elapsed),
    elapsedFraction: (elapsed.inSeconds / guardianWindow.inSeconds).clamp(0, 1),
    escalationTitle: '기관에도 바로 표시됐어요',
    escalationNote:
        '비상은 기다리지 않고 보호자와 기관에 같이 알려요. '
        '${ack == null ? '아직 아무도 확인하지 않았어요.' : '${subj(actorName(ack))} ${hm(ack.createdAt)}에 확인했어요.'}',
    timeline: timeline(a, now, seconds: true),
    env:
        _env(d, now) ??
        const EnvNow(
          receivedAt: '받은 기록 없음',
          temperature: '-',
          humidity: '-',
          motionAgo: '-',
        ),
    state: state,
  );
}

NoResponseAlert _noResponse(
  AlertRow a,
  DateTime now,
  DeviceNow? d,
  List<HourMotion> hours,
  AlertState state,
) {
  // 지금 상태는 기기 값으로, 알림 설명은 알림을 만들 때의 값으로 (I3 7절)
  final lastMotion = d?.lastMotionAt ?? a.lastMotionAt;
  final atAlert = a.lastMotionAt ?? lastMotion;
  final quiet = atAlert == null || atAlert.isAfter(a.createdAt)
      ? null
      : a.createdAt.difference(atAlert);
  final movedAfter = lastMotion != null && lastMotion.isAfter(a.createdAt);
  final deadline = a.createdAt.add(guardianWindow);
  final remaining = deadline.difference(now);
  final ack = a.firstHumanResponse;

  final String deadlineTitle;
  final String deadlineNote;
  final String remainingLabel;
  final double remainingFraction;
  if (ack != null) {
    deadlineTitle = '${subj(actorName(ack))} ${hm(ack.createdAt)}에 확인했어요';
    // 이미 기관으로 넘어간 뒤의 확인이나 담당자의 확인이면 "넘어가지 않는다"가 틀린 말이다
    deadlineNote = a.stage == 'agency' || ack.role == 'staff'
        ? '기관 담당자도 이 알림을 보고 있어요.'
        : '기관 담당자에게 넘어가지 않아요.';
    remainingLabel = '확인';
    remainingFraction = 0;
  } else if (a.stage == 'agency' || remaining.isNegative) {
    deadlineTitle = '기관 담당자에게 넘어갔어요';
    deadlineNote = '30분 동안 확인이 없어 기관에도 알렸어요.';
    remainingLabel = '0분';
    remainingFraction = 0;
  } else {
    deadlineTitle = '보호자 확인 마감 ${hm(deadline)}';
    deadlineNote = '확인이 없으면 기관 담당자에게 넘어가요.';
    remainingLabel = span(remaining);
    remainingFraction = (remaining.inSeconds / guardianWindow.inSeconds).clamp(
      0,
      1,
    );
  }

  // 최근 24시간의 시간별 움직임 (A1). 기록이 없는 시간은 null.
  final u = now.toUtc();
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
    '지금',
  ];

  return NoResponseAlert(
    id: a.id,
    title: '${_test(a)}대답 없음',
    time: hm(a.shownAt),
    description: quiet == null
        ? '${_alias(a)} · 오랫동안 움직임이 없어 가족 목소리로 여쭤봤지만 대답이 없었어요.'
        : '${_alias(a)} · ${span(quiet)} 동안 움직임이 없어 가족 목소리로 여쭤봤지만 대답이 없었어요.',
    deadlineTitle: deadlineTitle,
    deadlineNote: deadlineNote,
    remainingLabel: remainingLabel,
    remainingFraction: remainingFraction,
    motion: motion,
    quietFrom: quietFrom,
    axis: axis,
    quietNote: lastMotion == null
        ? '움직임 기록이 없어요'
        : movedAfter
        ? '알림 뒤 ${hm(lastMotion)}에 움직임이 있었어요'
        : '${hm(lastMotion)} 이후 ${span(now.difference(lastMotion))} 움직임 없음',
    state: state,
  );
}

InfoAlert _info(AlertRow a, DateTime now, DeviceNow? d, AlertState state) {
  final (title, description, guide) = switch (a.kind) {
    'offline' => (
      '기기 소식이 없어요',
      '${_alias(a)} · ${a.occurredAt == null ? '' : '${hm(a.occurredAt!)} 이후 '}기기에서 소식이 오지 않아요.',
      '기기 전원 플러그와 집 와이파이를 확인해 주세요.',
    ),
    'temp_high' => (
      '실내 온도가 높아요',
      '${_alias(a)} · 실내 온도가 높은 상태가 이어지고 있어요.',
      '어르신께 전화해 환기·냉방과 물 드시기를 권해 주세요.',
    ),
    'temp_low' => (
      '실내 온도가 낮아요',
      '${_alias(a)} · 실내 온도가 낮은 상태가 이어지고 있어요.',
      '어르신께 전화해 난방을 확인해 주세요.',
    ),
    _ => ('알림', _alias(a), '알림 내용을 확인해 주세요.'),
  };
  // 서버는 아무도 처리하지 않은(open) 알림만 저절로 닫는다. 끊김은 보호자 단계일 때만이다
  // (I3 5절 "다시 연결"). 6시간이 지나 기관 단계가 되면 사람이 닫아야 한다.
  final when = a.kind == 'offline' ? '다시 연결되면' : '온도가 돌아오면';
  final closing = switch (a.state) {
    'closed' => '',
    'open' when a.kind == 'offline' && a.stage == 'agency' =>
      ' 기관에도 알린 알림이라 저절로 닫히지 않아요. 상황이 끝나면 "알림 닫기"로 닫아 주세요.',
    'open' => ' 아무도 확인하지 않았으면 $when 알림이 저절로 닫혀요.',
    _ => ' 확인한 알림은 저절로 닫히지 않아요. 상황이 끝나면 "알림 닫기"로 닫아 주세요.',
  };
  return InfoAlert(
    kind: a.kind == 'offline' ? InfoKind.offline : InfoKind.temperature,
    id: a.id,
    title: '${_test(a)}$title',
    time: hm(a.shownAt),
    description: description,
    guide: '$guide$closing',
    timeline: timeline(a, now),
    env: _env(d, now),
    state: state,
  );
}

/// 처리 기록 (I3 5절 `alert_actions.type`)
List<TimelineEntry> timeline(AlertRow a, DateTime now, {bool seconds = false}) {
  String t(DateTime x) => seconds ? hms(x) : hm(x);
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
        '기관에 알림',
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

/// B8 처리 완료
ClosedAlert presentClosed(AlertRow a) {
  final first = a.firstHumanResponse;
  ActionRow? closer;
  for (final x in a.actions) {
    if (x.type == 'closed') closer = x;
  }
  final k = kst(a.closedAt ?? a.createdAt);
  return ClosedAlert(
    id: a.id,
    summary:
        '${_alias(a)} · ${kindLabel(a.kind)} · ${reasonLabel(a.closeReason)}',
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
    log: timeline(a, a.closedAt ?? a.createdAt),
  );
}
