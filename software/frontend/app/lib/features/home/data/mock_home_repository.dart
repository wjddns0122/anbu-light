import '../domain/home_repository.dart';
import '../domain/home_state.dart';

/// software/frontend/mock/data.json의 별칭과 Figma 예시 값.
class MockHomeRepository implements HomeRepository {
  const MockHomeRepository();

  static const normalId = 'h-005';
  static const checkingId = 'h-004';
  static const offlineId = 'h-003';
  static const alertId = 'h-002';
  static const emergencyId = 'h-001';

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    return switch (householdId) {
      checkingId => _checking,
      offlineId => _offline,
      alertId => _alert,
      emergencyId => _emergency,
      _ => _normal,
    };
  }

  static const _normal = NormalHome(
    householdId: normalId,
    alias: '하계동 E',
    deviceLabel: 'anbu-005 · 보호자5',
    checkedAt: '10:05 기준',
    quietLabel: '2분',
    quietFraction: 2 / 480,
    thresholdLabel: '/ 8시간',
    lastMotionText: '10:03에 움직임이 있었어요',
    lastSeenText: '1분 전에 기기 소식이 왔어요',
    env: EnvTrend(
      temperatureLabel: '24.0°C',
      humidityLabel: '40%',
      temperatures: [22.8, 22.4, 22.6, 23.0, 23.4, 23.2, 23.7, 24.0],
      humidities: [44, 44, 43, 43, 42, 41, 41, 40],
    ),
    todayMotion: [1, 0, 0, 0, 0, 1, 3, 9, 17, 22, 12, 9, 6, 7],
    todayAxis: ['0시', '3시', '6시', '9시', '지금'],
    insight: '아침 7~8시에 가장 많이 움직였어요',
  );

  static const _checking = CheckingHome(
    householdId: checkingId,
    alias: '공릉동 D',
    deviceLabel: 'anbu-004 · 보호자4',
    elapsedLabel: '8시간',
    elapsedCaption: '10분째',
    headline: '가족 목소리로 여쭤보는 중이에요',
    sinceText: '01:55 이후 움직임이 없어요',
    attempts: [
      AskAttempt(title: '1번째 · 09:55', result: '대답 없음'),
      AskAttempt(title: '2번째 · 10:00', result: '대답 없음'),
      AskAttempt(title: '3번째 · 10:05', result: '지금 여쭤보는 중', current: true),
    ],
    note: '버튼을 누르시면 바로 정상으로 돌아가요. 3번 모두 대답이 없으면 알림을 보내요.',
    motion: [
      32,
      38,
      26,
      38,
      32,
      19,
      13,
      6,
      6,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ],
    quietFrom: 9,
    axis: ['11시', '17시', '23시', '5시', '지금'],
    quietBadge: '8시간+',
  );

  static const _offline = OfflineHome(
    householdId: offlineId,
    alias: '월계동 C',
    deviceLabel: 'anbu-003 · 보호자3',
    offlineLabel: '4:25',
    offlineFraction: 0.735,
    sinceText: '05:40 이후 기기 소식이 없어요',
    note: '끊긴 동안은 움직임을 알 수 없어요',
    escalation: [
      EscalationStep(label: '10분 · 끊김 표시', time: '05:50', done: true),
      EscalationStep(label: '1시간 · 보호자 알림', time: '06:40', done: true),
      EscalationStep(label: '6시간 · 기관에도 표시', time: '11:40 예정', done: false),
    ],
    checklist: [
      '어르신께 전화해 보세요',
      '기기 플러그가 꽂혀 있나요?',
      '집 와이파이 공유기가 켜져 있나요?',
      '정전은 아니었나요?',
    ],
    lastRecord: LastRecord(
      timeLabel: '05:31 움직임',
      envText: '실내 13.8°C · 습도 55%',
      warning: '온도 낮음',
    ),
  );

  static const _alert = AlertHome(
    householdId: alertId,
    alias: '중계동 B',
    deviceLabel: 'anbu-002 · 보호자2',
    emergency: false,
    alertId: 'a-102',
    title: '대답 없음',
    time: '09:30',
    description: '8시간 동안 움직임이 없어 가족 목소리로 3번 여쭤봤지만 대답이 없었어요.',
    progressText: '보호자2가 09:41에 확인 · 처리 중',
    acknowledged: true,
  );

  static const _emergency = AlertHome(
    householdId: emergencyId,
    alias: '상계동 A',
    deviceLabel: 'anbu-001 · 보호자1',
    emergency: true,
    alertId: 'a-103',
    title: '비상 버튼을 눌렀어요',
    time: '09:59',
    description: '어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. 기관에도 같이 알렸어요.',
    progressText: '아직 아무도 확인하지 않았어요',
  );
}
