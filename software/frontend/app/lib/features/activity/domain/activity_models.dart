/// C2 최근 활동 · 오늘
class TodayActivity {
  const TodayActivity({
    required this.motionCount,
    required this.motionCompare,
    required this.longestRest,
    required this.longestRestRange,
    required this.statusBadge,
    required this.hourlyMotion,
    required this.sleepFrom,
    required this.sleepTo,
    required this.nowIndex,
    required this.temperatures,
    required this.humidities,
    required this.temperatureNow,
    required this.humidityNow,
    required this.lowTemperatureLimit,
  });

  final String motionCount;
  final String motionCompare;
  final String longestRest;
  final String longestRestRange;
  final String statusBadge;

  /// 0시~24시 시간별 횟수. 아직 오지 않은 시간은 null.
  final List<double?> hourlyMotion;
  final int sleepFrom;
  final int sleepTo;
  final int nowIndex;

  /// 30분 평균 (0시~지금)
  final List<double> temperatures;
  final List<double> humidities;
  final String temperatureNow;
  final String humidityNow;
  final double lowTemperatureLimit;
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

enum AlertReasonKind { temperature, noResponse, offline }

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
  });

  final String average;
  final List<String> dayLabels;

  /// 마지막 값이 오늘(진행 중)
  final List<double> dailyMotion;
  final List<double> temperatures;
  final List<double> humidities;
  final String temperatureRange;
  final String humidityRange;
  final List<AlertReason> reasons;

  int get reasonTotal => reasons.fold(0, (s, r) => s + r.count);
}
