import '../../life_settings/domain/life_settings.dart';

/// C2 최근 활동 · 오늘
/// 시간 칸은 A1 설계 5.3절을 따른다 (I3 7절): 기록이 없는 시간은 0이 아니라 null이다.
class TodayActivity {
  const TodayActivity({
    required this.alias,
    required this.motionCount,
    required this.motionCompare,
    required this.longestRest,
    required this.longestRestRange,
    required this.statusBadge,
    required this.hourlyMotion,
    required this.temperatures,
    required this.humidities,
    required this.temperatureNow,
    required this.humidityNow,
    this.live = true,
    this.motionNote = '시간별 감지 횟수',
    this.notice,
    this.nightFrom = defaultNightFrom,
    this.nightTo = defaultNightTo,
  });

  final String alias;
  final String motionCount;
  final String motionCompare;
  final String longestRest;
  final String longestRestRange;

  /// "10:04 기준" · "시험 모드" · "집계 전"
  final String statusBadge;

  /// 배지가 지금 기록을 센 값인지. 시험 모드·집계 전·갱신 지연이면 false.
  final bool live;

  /// 0시부터 지금까지 시간별 횟수. 기록이 없는 시간은 null. 마지막 칸이 지금 시간이다.
  final List<double?> hourlyMotion;

  /// 그래프 설명 (시험 모드·기록 없음 안내 포함)
  final String motionNote;

  /// 0시부터 지금까지 시간별 평균. 기록이 없는 시간은 null.
  final List<double?> temperatures;
  final List<double?> humidities;
  final String temperatureNow;
  final String humidityNow;

  /// 화면이 비어 보이는 까닭 (시험 모드, 기록 없음). 없으면 null.
  final String? notice;

  /// 가구의 주무시는 시간 (한국 시간 0시부터 분, F14). 그래프의 밤 띠로 그린다.
  final int nightFrom;
  final int nightTo;

  int get nowIndex => hourlyMotion.length - 1;
}

class AlertReason {
  const AlertReason({
    required this.label,
    required this.count,
    required this.kind,
  });

  final String label;
  final int count;
  final AlertReasonKind kind;
}

/// `alerts.kind` 다섯 가지. `temp_high`·`temp_low`는 온도로 묶는다 (I3 11절).
enum AlertReasonKind { emergency, noResponse, temperature, offline }

/// C3 최근 활동 · 7일
class WeekActivity {
  const WeekActivity({
    required this.average,
    required this.dayLabels,
    required this.dailyMotion,
    required this.temperatures,
    required this.humidities,
    required this.temperatureRange,
    required this.humidityRange,
    required this.reasons,
    this.motionNote = '하루 감지 횟수',
    this.reasonNote = '알림이 온 이유',
    this.notice,
  });

  final String average;
  final List<String> dayLabels;

  /// 날마다 감지 횟수. 기록이 있는 시간이 하나도 없는 날은 null (I3 7절).
  /// 마지막 값이 오늘(진행 중).
  final List<double?> dailyMotion;

  /// 그래프 설명 (빠진 시간·시험 모드 안내 포함)
  final String motionNote;

  /// 최근 7일 시간별 평균. 기록이 없는 시간은 null.
  final List<double?> temperatures;
  final List<double?> humidities;
  final String temperatureRange;
  final String humidityRange;

  /// 지난 30일 알림. 시험 알림은 뺀다 (I3 1절 7번).
  final List<AlertReason> reasons;
  final String reasonNote;

  /// 화면이 비어 보이는 까닭 (시험 모드, 기록 없음). 없으면 null.
  final String? notice;

  int get reasonTotal => reasons.fold(0, (s, r) => s + r.count);
}
