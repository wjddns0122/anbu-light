import '../../../core/domain/household_status.dart';

/// 홈 화면 한 장에 필요한 값. 가구 상태에 따라 모양이 달라진다 (B1~B3).
sealed class HomeState {
  const HomeState({
    required this.householdId,
    required this.alias,
    required this.deviceLabel,
  });

  final String householdId;
  final String alias;

  /// "anbu-005 · 보호자5"
  final String deviceLabel;

  HouseholdStatus get status;
}

class EnvTrend {
  const EnvTrend({
    required this.temperatureLabel,
    required this.humidityLabel,
    required this.temperatures,
    required this.humidities,
    this.staleLabel,
  });

  final String temperatureLabel;
  final String humidityLabel;

  /// 시간별 평균. 기록이 없는 시간은 null.
  final List<double?> temperatures;
  final List<double?> humidities;

  /// 오래된 온습도면 언제 값인지 ("09:10 값"), 아니면 null
  final String? staleLabel;
}

/// B1 정상
class NormalHome extends HomeState {
  const NormalHome({
    required super.householdId,
    required super.alias,
    required super.deviceLabel,
    required this.checkedAt,
    required this.quietLabel,
    required this.quietFraction,
    required this.thresholdLabel,
    required this.lastMotionText,
    required this.lastSeenText,
    required this.env,
    required this.todayMotion,
    required this.todayAxis,
    required this.insight,
    this.quietNote = '8시간이 되면 확인을 시작해요',
    this.motionNote = '시간별 감지 횟수',
  });

  /// "10:05 기준"
  final String checkedAt;
  final String quietLabel;
  final double quietFraction;
  final String thresholdLabel;
  final String lastMotionText;
  final String lastSeenText;
  final EnvTrend env;

  /// 0시부터 지금까지 시간별 감지 횟수. 기록이 없는 시간은 null.
  final List<double?> todayMotion;
  final List<String> todayAxis;
  final String insight;

  /// 언제 본인 확인을 시작하는지. 밤과 시험 모드에는 다르다.
  final String quietNote;

  /// 그래프 설명 (시험 모드·기록 없음 안내 포함)
  final String motionNote;

  @override
  HouseholdStatus get status => HouseholdStatus.normal;
}

class AskAttempt {
  const AskAttempt({
    required this.title,
    required this.result,
    this.current = false,
  });

  final String title;
  final String result;
  final bool current;
}

/// B2 확인 중 (가족 목소리로 여쭤보는 중)
class CheckingHome extends HomeState {
  const CheckingHome({
    required super.householdId,
    required super.alias,
    required super.deviceLabel,
    required this.elapsedLabel,
    required this.elapsedCaption,
    required this.headline,
    required this.sinceText,
    required this.attempts,
    required this.note,
    required this.motion,
    required this.quietFrom,
    required this.axis,
    required this.quietBadge,
    this.motionNote = '시간별 감지 횟수',
  });

  final String elapsedLabel;
  final String elapsedCaption;
  final String headline;
  final String sinceText;
  final List<AskAttempt> attempts;
  final String note;
  final List<double?> motion;

  /// 이 막대부터 끝까지 "움직임 없음" 구간
  final int quietFrom;
  final List<String> axis;
  final String quietBadge;

  /// 그래프 설명 (시험 모드·기록 없음 안내 포함)
  final String motionNote;

  @override
  HouseholdStatus get status => HouseholdStatus.checking;
}

class EscalationStep {
  const EscalationStep({
    required this.label,
    required this.time,
    required this.done,
  });

  final String label;
  final String time;
  final bool done;
}

class LastRecord {
  const LastRecord({
    required this.timeLabel,
    required this.envText,
    this.warning,
  });

  final String timeLabel;
  final String envText;

  /// "온도 낮음" 같은 경고 (없으면 null)
  final String? warning;
}

/// B3 연결 끊김
class OfflineHome extends HomeState {
  const OfflineHome({
    required super.householdId,
    required super.alias,
    required super.deviceLabel,
    required this.offlineLabel,
    required this.offlineFraction,
    required this.sinceText,
    required this.note,
    required this.escalation,
    required this.checklist,
    required this.lastRecord,
    this.title = '연결 끊김',
    this.everSeen = true,
  });

  final String offlineLabel;
  final double offlineFraction;
  final String sinceText;
  final String note;
  final List<EscalationStep> escalation;
  final List<String> checklist;
  final LastRecord lastRecord;

  /// "연결 끊김" · "기기 없음" · "아직 수신 없음" (I3 10절 11번)
  final String title;

  /// 이 가구에서 기기 소식을 받은 적이 있는지. 없으면 끊긴 것이 아니다.
  final bool everSeen;

  @override
  HouseholdStatus get status => HouseholdStatus.offline;
}

/// 알림·비상 진행 중 (F3 "알림"). 홈에서는 요약만 보여 주고 알림 상세로 보낸다.
class AlertHome extends HomeState {
  const AlertHome({
    required super.householdId,
    required super.alias,
    required super.deviceLabel,
    required this.emergency,
    required this.alertId,
    required this.title,
    required this.time,
    required this.description,
    required this.progressText,
    this.acknowledged = false,
  });

  /// 비상 버튼이면 true (`emergency`), 무응답·온도면 false (`alert`)
  final bool emergency;
  final String alertId;
  final String title;
  final String time;
  final String description;

  /// "보호자2가 09:41에 확인 · 처리 중"
  final String progressText;

  /// 누군가 이미 확인했는지 (알림 상태가 `open`이 아님). B9 "확인했어요"를 끈다.
  final bool acknowledged;

  @override
  HouseholdStatus get status =>
      emergency ? HouseholdStatus.emergency : HouseholdStatus.alert;
}
