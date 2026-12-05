/// 알림 닫는 이유 (PRD 8장 close_reason 중 보호자가 고르는 것)
enum CloseReason { normal, outing, hospital, deviceIssue, visitRequest }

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
    required this.title,
    required this.time,
    required this.description,
  });

  final String id;
  final String title;
  final String time;
  final String description;
}

class NoResponseAlert extends AlertDetail {
  const NoResponseAlert({
    required super.id,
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
  });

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
    required super.title,
    required super.time,
    required super.description,
    required this.elapsedLabel,
    required this.elapsedFraction,
    required this.escalationTitle,
    required this.escalationNote,
    required this.timeline,
    required this.env,
  });

  final String elapsedLabel;
  final double elapsedFraction;
  final String escalationTitle;
  final String escalationNote;
  final List<TimelineEntry> timeline;
  final EnvNow env;
}

/// C1 진행 중 알림
class OngoingAlert {
  const OngoingAlert({
    required this.id,
    required this.alias,
    required this.time,
    required this.statusText,
  });

  final String id;
  final String alias;
  final String time;
  final String statusText;
}

enum PastAlertResult { resolved, deviceIssue }

class PastAlert {
  const PastAlert({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.result,
  });

  final String id;
  final String title;
  final String subtitle;
  final PastAlertResult result;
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
  });

  final String id;
  final String summary;
  final List<ClosedStat> stats;
  final String date;
  final List<TimelineEntry> log;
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
