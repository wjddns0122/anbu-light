import '../../../core/domain/household_status.dart';

/// 알림을 닫는 이유 (PRD 5장 종료 사유, DB `alerts.close_reason`).
/// 오탐률 계산과 AI 라벨의 근거라서 DB 값과 하나씩 맞춘다.
enum CloseReason {
  normal('normal'),
  outing('outing'),
  hospital('hospital'),
  ems('ems'),
  deviceIssue('device_issue'),
  falseAlarm('false_alarm');

  const CloseReason(this.dbValue);
  final String dbValue;
}

/// 알림 처리 단계 (PRD 5장 `발생 → 확인함 → (방문 요청) → 종료`,
/// DB `alerts.state`).
enum AlertState {
  open('open'),
  acknowledged('acknowledged'),
  visitRequested('visit_requested'),
  closed('closed');

  const AlertState(this.dbValue);
  final String dbValue;
}

/// 처리 기록 점 색의 의미
enum TimelineTone { neutral, motion, emergency, acknowledged, closed }

class TimelineEntry {
  const TimelineEntry({
    required this.time,
    required this.label,
    required this.tone,
    this.detail,
  });

  final String time;
  final String label;
  final String? detail;
  final TimelineTone tone;
}

/// 알림 상세 (B5 대답 없음 / B6 비상 버튼)
sealed class AlertDetail {
  const AlertDetail({
    required this.id,
    required this.householdId,
    required this.alias,
    required this.title,
    required this.time,
    required this.description,
    this.state = AlertState.open,
    this.staffed = true,
    this.visit,
  });

  final String id;
  final String householdId;

  /// 가구 별칭
  final String alias;
  final String title;
  final String time;
  final String description;

  /// 지금 처리 단계. "확인했어요"·"방문 요청"을 이미 했는지 보여 준다.
  final AlertState state;

  /// 이 가구에 배정된 기관 담당자가 있는지 (I3 3절 `staff_count`).
  /// 없으면 방문을 요청해도 볼 사람이 없다.
  final bool staffed;

  /// 담당자가 넣은 방문 결과. 없으면 null.
  final VisitResult? visit;

  AlertDetail withState(AlertState state);
}

class NoResponseAlert extends AlertDetail {
  const NoResponseAlert({
    required super.id,
    required super.householdId,
    required super.alias,
    required super.title,
    required super.time,
    required super.description,
    required this.deadlineTitle,
    required this.deadlineNote,
    required this.remainingLabel,
    required this.remainingFraction,
    required this.motion,
    required this.quietFrom,
    required this.axis,
    required this.quietNote,
    super.state,
    super.staffed,
    super.visit,
  });

  @override
  NoResponseAlert withState(AlertState state) => NoResponseAlert(
    id: id,
    householdId: householdId,
    alias: alias,
    title: title,
    time: time,
    description: description,
    deadlineTitle: deadlineTitle,
    deadlineNote: deadlineNote,
    remainingLabel: remainingLabel,
    remainingFraction: remainingFraction,
    motion: motion,
    quietFrom: quietFrom,
    axis: axis,
    quietNote: quietNote,
    state: state,
    staffed: staffed,
    visit: visit,
  );

  final String deadlineTitle;
  final String deadlineNote;
  final String remainingLabel;
  final double remainingFraction;
  final List<double?> motion;
  final int quietFrom;
  final List<String> axis;
  final String quietNote;
}

class EnvNow {
  const EnvNow({
    required this.receivedAt,
    required this.temperature,
    required this.humidity,
    required this.motionAgo,
  });

  final String receivedAt;
  final String temperature;
  final String humidity;
  final String motionAgo;
}

class EmergencyAlert extends AlertDetail {
  const EmergencyAlert({
    required super.id,
    required super.householdId,
    required super.alias,
    required super.title,
    required super.time,
    required super.description,
    required this.elapsedLabel,
    required this.elapsedFraction,
    required this.escalationTitle,
    required this.escalationNote,
    required this.timeline,
    required this.env,
    super.state,
    super.staffed,
    super.visit,
  });

  @override
  EmergencyAlert withState(AlertState state) => EmergencyAlert(
    id: id,
    householdId: householdId,
    alias: alias,
    title: title,
    time: time,
    description: description,
    elapsedLabel: elapsedLabel,
    elapsedFraction: elapsedFraction,
    escalationTitle: escalationTitle,
    escalationNote: escalationNote,
    timeline: timeline,
    env: env,
    state: state,
    staffed: staffed,
    visit: visit,
  );

  final String elapsedLabel;
  final double elapsedFraction;
  final String escalationTitle;
  final String escalationNote;
  final List<TimelineEntry> timeline;
  final EnvNow env;
}

enum InfoKind { temperature, offline }

/// 온도·연결 끊김 알림 상세 (Figma 없음, I3 11절 "온도·연결 끊김 알림의 상세 화면도 더한다")
class InfoAlert extends AlertDetail {
  const InfoAlert({
    required this.kind,
    required super.id,
    required super.householdId,
    required super.alias,
    required super.title,
    required super.time,
    required super.description,
    required this.guide,
    required this.timeline,
    this.env,
    super.state,
    super.staffed,
    super.visit,
  });

  @override
  InfoAlert withState(AlertState state) => InfoAlert(
    kind: kind,
    id: id,
    householdId: householdId,
    alias: alias,
    title: title,
    time: time,
    description: description,
    guide: guide,
    timeline: timeline,
    env: env,
    state: state,
    staffed: staffed,
    visit: visit,
  );

  final InfoKind kind;

  /// 보호자가 할 일 (예: 전원과 와이파이를 확인해 주세요)
  final String guide;
  final List<TimelineEntry> timeline;

  /// 기기에서 마지막으로 받은 온습도. 받은 적이 없으면 null.
  final EnvNow? env;
}

/// C1 진행 중 알림
class OngoingAlert {
  const OngoingAlert({
    required this.id,
    required this.householdId,
    required this.alias,
    required this.time,
    required this.statusText,
    this.status = HouseholdStatus.alert,
  });

  final String id;
  final String householdId;
  final String alias;
  final String time;
  final String statusText;

  /// `alert`(무응답·온도) 또는 `emergency`(비상 버튼)
  final HouseholdStatus status;
}

class PastAlert {
  const PastAlert({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.reason,
  });

  final String id;
  final String title;
  final String subtitle;

  /// 닫은 이유. 오탐률·AI 라벨에 쓰므로 결과를 뭉뚱그리지 않고 그대로 둔다.
  final CloseReason reason;
}

class AlertList {
  const AlertList({
    required this.responseAverage,
    required this.responseBars,
    required this.ongoing,
    required this.past,
  });

  final String responseAverage;

  /// 30일 중 알림이 있던 날만 값 (확인까지 걸린 분)
  final List<double?> responseBars;
  final List<OngoingAlert> ongoing;
  final List<PastAlert> past;
}

class ClosedStat {
  const ClosedStat(this.label, this.value);
  final String label;
  final String value;
}

/// B8 처리 완료
class ClosedAlert {
  const ClosedAlert({
    required this.id,
    required this.summary,
    required this.stats,
    required this.date,
    required this.log,
    this.visit,
  });

  final String id;
  final String summary;
  final List<ClosedStat> stats;
  final String date;
  final List<TimelineEntry> log;
  final VisitResult? visit;
}

/// 기관 담당자가 대시보드에서 넣은 방문 결과 (`visit_results`, I3 5절)
class VisitResult {
  const VisitResult({
    required this.visitedAt,
    required this.metWith,
    required this.reason,
    required this.by,
    this.memo,
  });

  final String visitedAt;

  /// 누구를 만났는지
  final String metWith;
  final String reason;

  /// 넣은 사람
  final String by;
  final String? memo;
}

/// B4 잠금 화면 푸시 문구 예시 (개발용 미리 보기)
enum PushKind { emergency, alert, offline, temperature }

class PushPreview {
  const PushPreview({
    required this.kind,
    required this.ago,
    required this.title,
    required this.body,
    this.actions = const [],
  });

  final PushKind kind;
  final String ago;
  final String title;
  final String body;
  final List<String> actions;
}
