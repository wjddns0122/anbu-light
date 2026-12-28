/// 서버(I3 3·4·7절)가 주는 가구 상태와 시간별 활동을 그대로 담는다.
/// 화면 글자는 `home_presenter.dart`가 만든다.
library;

/// `household_status` 한 행 (I3 3절)
class HouseholdRow {
  const HouseholdRow({
    required this.householdId,
    required this.alias,
    required this.status,
    required this.statusRank,
    this.statusAt,
    this.openAlertId,
    this.openAlertCount = 0,
    this.openAlertStage,
    this.openAlertOccurredAt,
    this.deviceId,
    this.lastSeenAt,
    this.lastMotionAt,
    this.tempC,
    this.humidity,
    this.envAt,
    this.envSimulated = false,
    this.checkStartedAt,
    this.askCount = 0,
    this.staffCount = 1,
    this.sensorErrorAt,
  });

  factory HouseholdRow.fromJson(Map<String, dynamic> j) => HouseholdRow(
    householdId: j['household_id'] as String,
    alias: j['alias'] as String?,
    status: j['status'] as String,
    statusRank: (j['status_rank'] as num?)?.toInt() ?? 5,
    statusAt: _time(j['status_at']),
    openAlertId: j['open_alert_id'] as String?,
    openAlertCount: (j['open_alert_count'] as num?)?.toInt() ?? 0,
    openAlertStage: j['open_alert_stage'] as String?,
    openAlertOccurredAt: _time(j['open_alert_occurred_at']),
    deviceId: j['device_id'] as String?,
    lastSeenAt: _time(j['last_seen_at']),
    lastMotionAt: _time(j['last_motion_at']),
    tempC: (j['temp_c'] as num?)?.toDouble(),
    humidity: (j['humidity'] as num?)?.toDouble(),
    envAt: _time(j['env_at']),
    envSimulated: j['env_simulated'] as bool? ?? false,
    checkStartedAt: _time(j['check_started_at']),
    askCount: (j['ask_count'] as num?)?.toInt() ?? 0,
    staffCount: (j['staff_count'] as num?)?.toInt() ?? 1,
    sensorErrorAt: _time(j['sensor_error_at']),
  );

  static const columns =
      'household_id, alias, status, status_rank, status_at, '
      'open_alert_id, open_alert_count, open_alert_stage, '
      'open_alert_occurred_at, device_id, last_seen_at, '
      'last_motion_at, temp_c, humidity, env_at, env_simulated, '
      'check_started_at, ask_count, staff_count, '
      'sensor_error_at';

  final String householdId;
  final String? alias;

  /// `emergency` · `alert` · `offline` · `checking` · `normal`
  final String status;
  final int statusRank;

  /// 서버가 기기 상태를 마지막으로 계산한 시각 ("09:03 기준")
  final DateTime? statusAt;
  final String? openAlertId;
  final int openAlertCount;
  final String? openAlertStage;
  final DateTime? openAlertOccurredAt;
  final String? deviceId;
  final DateTime? lastSeenAt;
  final DateTime? lastMotionAt;
  final double? tempC;
  final double? humidity;
  final DateTime? envAt;

  /// 흉내 온도(시험 명령)인지
  final bool envSimulated;
  final DateTime? checkStartedAt;
  final int askCount;

  /// 배정된 담당자 수. 0이면 기관 안내를 보이지 않는다 (I3 3절 "기관 연결")
  final int staffCount;

  /// 온습도 센서 오류가 이어지고 있으면 그 시작 시각 (I3 3절 "센서 점검")
  final DateTime? sensorErrorAt;
}

/// `hourly_activity`의 한 시간 칸 (A1, I3 7절)
class HourRow {
  const HourRow({
    required this.hour,
    required this.motion,
    required this.coveredMin,
    this.testN = 0,
    this.tempAvg,
    this.humAvg,
    this.tempMin,
    this.tempMax,
    this.humMin,
    this.humMax,
  });

  factory HourRow.fromJson(Map<String, dynamic> j) => HourRow(
    hour: _time(j['hour'])!,
    motion: (j['motion'] as num?)?.toInt() ?? 0,
    coveredMin: (j['covered_min'] as num?)?.toInt() ?? 0,
    testN: (j['test_n'] as num?)?.toInt() ?? 0,
    tempAvg: _at(j['temp'], 1),
    humAvg: _at(j['hum'], 1),
    tempMin: _at(j['temp'], 0),
    tempMax: _at(j['temp'], 2),
    humMin: _at(j['hum'], 0),
    humMax: _at(j['hum'], 2),
  );

  static const columns = 'hour, motion, covered_min, test_n, temp, hum';

  /// 그 시간이 시작되는 순간 (KST 정시)
  final DateTime hour;
  final int motion;

  /// 기록으로 덮인 분. 0이면 "기록 없음"이다 (I3 7절).
  final int coveredMin;

  /// 세지 않은 시험 모드 기록 수 (A1 설계 5.3절 4·6행)
  final int testN;
  final double? tempAvg;
  final double? humAvg;

  /// 그 시간의 최저·최고. 기준(15℃ 등)과 견주는 글은 평균이 아니라 이것으로 만든다
  /// (A1 설계 5.3절 "온습도 그래프").
  final double? tempMin;
  final double? tempMax;
  final double? humMin;
  final double? humMax;

  bool get covered => coveredMin > 0;
}

/// [최소, 평균, 최대]의 [i]번째 값
double? _at(Object? v, int i) {
  if (v is! List || v.length <= i) return null;
  return (v[i] as num?)?.toDouble();
}

DateTime? _time(Object? v) => v == null ? null : DateTime.parse(v as String);
