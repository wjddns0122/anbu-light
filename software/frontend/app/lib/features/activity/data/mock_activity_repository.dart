import '../domain/activity_models.dart';
import '../domain/activity_repository.dart';

/// 하계동 E 예시 값 (Figma C2·C3). 개발용 화면과 시험에서 쓴다.
class MockActivityRepository implements ActivityRepository {
  const MockActivityRepository();

  @override
  Future<TodayActivity> fetchToday(String? householdId) async =>
      const TodayActivity(
        alias: '하계동 E',
        motionCount: '42회',
        motionCompare: '어제 10시까지 38회',
        longestRest: '6시간',
        longestRestRange: '0시 ~ 6시 · 밤 포함',
        statusBadge: '10:04 기준',
        hourlyMotion: [0, 0, 0, 0, 0, 0, 2, 4, 12, 18, 16],
        temperatures: [
          22.4,
          22.2,
          22.0,
          21.9,
          21.8,
          21.8,
          21.9,
          22.1,
          22.3,
          22.6,
          24.0,
        ],
        humidities: [44, 44, 44, 43, 43, 43, 43, 42, 42, 42, 40],
        temperatureNow: '지금 24.0°C',
        humidityNow: '지금 40%',
      );

  @override
  Future<WeekActivity> fetchWeek(String? householdId) async =>
      const WeekActivity(
        average: '평균 43회',
        dayLabels: ['목', '금', '토', '일', '월', '화', '오늘'],
        dailyMotion: [40, 47, 43, 38, 50, 42, 13],
        temperatures: [22.4, 23.2, 21.8, 22.2, 23.4, 22.6, 21.9, 23.0, 24.0],
        humidities: [42, 40.5, 43, 44, 41, 40.5, 43.5, 44.5, 42],
        temperatureRange: '온도 21~24°C',
        humidityRange: '습도 40~45%',
        reasons: [
          AlertReason(
            label: '비상 버튼',
            count: 0,
            kind: AlertReasonKind.emergency,
          ),
          AlertReason(
            label: '대답 없음 (12.14)',
            count: 1,
            kind: AlertReasonKind.noResponse,
          ),
          AlertReason(
            label: '실내 온도 (12.29)',
            count: 1,
            kind: AlertReasonKind.temperature,
          ),
          AlertReason(label: '연결 끊김', count: 0, kind: AlertReasonKind.offline),
        ],
      );
}
