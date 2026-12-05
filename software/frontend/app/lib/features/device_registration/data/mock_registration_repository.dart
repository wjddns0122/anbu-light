import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

class MockRegistrationRepository implements RegistrationRepository {
  const MockRegistrationRepository();

  @override
  Future<RegistrationInfo> fetchInfo() async => const RegistrationInfo(
        device: FoundDevice(
          deviceId: 'anbu-005',
          detail: '펌웨어 0.3.0 · 처음 등록하는 기기',
        ),
        defaultAlias: '하계동 E',
        relations: ['자녀', '배우자', '형제·자매', '이웃·지인', '기타'],
        guardianName: '보호자5',
        setupSteps: [
          SetupStep(
            title: '기기를 콘센트에 꽂아요',
            detail: '노란불이 천천히 깜빡이면 준비됐어요',
            state: SetupStepState.done,
          ),
          SetupStep(
            title: 'ANBU-005 와이파이에 연결',
            detail: '휴대폰 와이파이 목록에서 선택 · 비밀번호 없음',
            state: SetupStepState.current,
          ),
          SetupStep(
            title: '집 와이파이 이름·비밀번호 입력',
            detail: '연결되면 설정 화면이 자동으로 열려요',
            state: SetupStepState.todo,
          ),
          SetupStep(
            title: '초록불이 켜지면 끝',
            detail: '보통 1분 안에 연결돼요',
            state: SetupStepState.todo,
          ),
        ],
        networks: [
          WifiNetwork(ssid: 'ANBU-005', isDevice: true),
          WifiNetwork(ssid: 'MyHome_2.4G'),
          WifiNetwork(ssid: 'MyHome_5G', unsupported: true),
        ],
        completion: [
          CompletionItem('기기 연결', '초록불 켜짐'),
          CompletionItem('첫 소식 받음', '10:04:58'),
          CompletionItem('가족 음성 저장', '0:06 · 16kHz 모노'),
          CompletionItem('알림 받기', '켜짐'),
        ],
        watchSteps: [
          WatchStep(WatchStepKind.motion, '8시간\n움직임 없음'),
          WatchStep(WatchStepKind.voice, '가족 목소리로\n3번 여쭘'),
          WatchStep(WatchStepKind.guardian, '대답 없으면\n보호자 알림'),
          WatchStep(WatchStepKind.agency, '30분 뒤\n기관 표시'),
        ],
      );
}
