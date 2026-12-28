import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';

/// mock/data.json의 알림(a-101~a-103, a-090)과 Figma 예시 값.
/// 처리 단계(확인함·방문 요청)는 앱이 켜져 있는 동안만 기억한다.
class MockAlertRepository implements AlertRepository {
  MockAlertRepository();

  final _states = <String, AlertState>{};

  static const noResponseId = 'a-102';
  static const emergencyId = 'a-103';

  @override
  Future<AlertList> fetchAlerts() async => const AlertList(
    responseAverage: '평균 11분',
    responseBars: [
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      8,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      23,
      null,
      null,
      null,
      null,
      11,
      11,
    ],
    ongoing: [
      OngoingAlert(
        id: noResponseId,
        householdId: 'mock-b',
        alias: '중계동 B',
        time: '09:30',
        statusText: '대답 없음 · 보호자2가 09:41에 확인 · 처리 중',
      ),
    ],
    past: [
      PastAlert(
        id: 'a-090',
        title: '온도 낮음 → 정상',
        subtitle: '하계동 E · 12.29 · 23분 만에 닫음',
        reason: CloseReason.normal,
      ),
      PastAlert(
        id: 'a-071',
        title: '대답 없음 → 외출',
        subtitle: '하계동 E · 12.14 · 8분 만에 닫음',
        reason: CloseReason.outing,
      ),
      PastAlert(
        id: 'a-058',
        title: '연결 끊김 → 기기 문제',
        subtitle: '하계동 E · 12.08 · 플러그 빠짐',
        reason: CloseReason.deviceIssue,
      ),
    ],
  );

  @override
  Future<AlertDetail> fetchDetail(String alertId) async {
    final detail = alertId == emergencyId ? _emergency : _noResponse;
    return detail.withState(_states[alertId] ?? AlertState.open);
  }

  @override
  Future<void> acknowledge(String alertId) async {
    _states[alertId] ??= AlertState.acknowledged;
  }

  @override
  Future<void> requestVisit(String alertId) async {
    _states[alertId] = AlertState.visitRequested;
  }

  /// 예시 화면을 계속 볼 수 있게 닫은 뒤에도 목록에서 빼지 않는다.
  @override
  Future<void> close(String alertId, CloseReason reason) async {}

  @override
  Future<ClosedAlert> fetchClosed(String alertId) async => const ClosedAlert(
    id: noResponseId,
    summary: '중계동 B · 정상 · 통화했어요',
    stats: [
      ClosedStat('알림 → 확인', '11분'),
      ClosedStat('여쭤본 횟수', '3번'),
      ClosedStat('처리한 사람', '보호자2'),
    ],
    date: '12월 30일',
    log: [
      TimelineEntry(
        time: '01:12',
        label: '마지막 움직임',
        tone: TimelineTone.neutral,
      ),
      TimelineEntry(
        time: '09:12',
        label: '8시간 지남 · 3번 여쭤봄',
        detail: '5분 간격, 대답 없음',
        tone: TimelineTone.neutral,
      ),
      TimelineEntry(
        time: '09:30',
        label: '보호자 알림',
        detail: '중계동 B',
        tone: TimelineTone.neutral,
      ),
      TimelineEntry(
        time: '09:41',
        label: '보호자2 확인',
        detail: '11분 만에',
        tone: TimelineTone.acknowledged,
      ),
      TimelineEntry(
        time: '09:44',
        label: '알림 닫음 · 정상(통화)',
        detail: '기관 방문 불필요',
        tone: TimelineTone.closed,
      ),
    ],
  );

  @override
  Future<List<PushPreview>> fetchPushPreviews() async => const [
    PushPreview(
      kind: PushKind.emergency,
      ago: '지금',
      title: '상계동 A · 비상 버튼',
      body: '09:59에 비상 버튼을 눌렀어요. 위급하면 119에 먼저 전화하세요.',
      actions: ['119 전화', '전화 걸기', '열기'],
    ),
    PushPreview(
      kind: PushKind.alert,
      ago: '35분 전',
      title: '중계동 B · 대답이 없어요',
      body: '8시간 움직임이 없어 3번 여쭤봤지만 대답이 없었어요. 10:00까지 확인해 주세요.',
      actions: ['확인했어요', '전화 걸기'],
    ),
    PushPreview(
      kind: PushKind.offline,
      ago: '3시간 전',
      title: '월계동 C · 기기 소식 없음',
      body: '1시간 넘게 기기 소식이 없어요. 전원과 와이파이를 확인해 주세요.',
    ),
    PushPreview(
      kind: PushKind.temperature,
      ago: '어제',
      title: '하계동 E · 실내 온도 낮음',
      body: '실내 온도가 15°C 아래로 30분 넘게 내려갔어요.',
    ),
  ];

  static const _noResponse = NoResponseAlert(
    id: noResponseId,
    householdId: 'mock-b',
    alias: '중계동 B',
    title: '대답 없음',
    time: '09:30',
    description: '중계동 B · 8시간 동안 움직임이 없어 가족 목소리로 3번 여쭤봤지만 대답이 없었어요.',
    deadlineTitle: '보호자 확인 마감 10:00',
    deadlineNote: '확인이 없으면 기관 담당자에게 넘어가요.',
    remainingLabel: '25분',
    remainingFraction: 0.833,
    motion: [
      47,
      62,
      39,
      70,
      54,
      47,
      62,
      39,
      47,
      31,
      23,
      16,
      8,
      8,
      8,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ],
    quietFrom: 15,
    axis: ['11시', '17시', '23시', '5시', '지금'],
    quietNote: '01:12 이후 8시간 53분 움직임 없음',
  );

  static const _emergency = EmergencyAlert(
    id: emergencyId,
    householdId: 'mock-a',
    alias: '상계동 A',
    title: '비상 버튼을 눌렀어요',
    time: '09:59',
    description: '상계동 A · 어르신이 기기의 큰 버튼을 3초 동안 눌렀어요. 기기에서는 취소할 수 없어요.',
    elapsedLabel: '6분',
    elapsedFraction: 0.2,
    escalationTitle: '기관에도 바로 표시됐어요',
    escalationNote: '비상은 기다리지 않고 보호자와 기관에 같이 알려요. 아직 아무도 확인하지 않았어요.',
    timeline: [
      TimelineEntry(
        time: '09:58:12',
        label: '마지막 움직임',
        tone: TimelineTone.motion,
      ),
      TimelineEntry(
        time: '09:59:30',
        label: '비상 버튼 3초',
        tone: TimelineTone.emergency,
      ),
      TimelineEntry(
        time: '09:59:31',
        label: '보호자1 · 기관에 알림',
        tone: TimelineTone.emergency,
      ),
      TimelineEntry(
        time: '10:05',
        label: '확인 대기 중',
        tone: TimelineTone.neutral,
      ),
    ],
    env: EnvNow(
      receivedAt: '10:04:41 수신',
      temperature: '21.4°C',
      humidity: '38%',
      motionAgo: '7분 전',
    ),
  );
}
