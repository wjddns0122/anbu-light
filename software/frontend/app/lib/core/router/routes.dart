/// 화면 경로. 화면 코드는 문자열 대신 이 값을 쓴다.
abstract final class Routes {
  /// A0 글자 크기 (F13, 처음 켤 때 로그인 전에 한 번)
  static const textSize = '/onboarding/text-size';

  static const login = '/login';
  static const loginCode = '/login/code';
  static const notifications = '/onboarding/notifications';

  static const registerQr = '/register/qr';
  static const registerInfo = '/register/info';
  static const registerWifi = '/register/wifi';
  static const registerVoice = '/register/voice';
  static const registerDone = '/register/done';

  static const home = '/home';
  static const alerts = '/alerts';
  static String alertDetail(String id) => '/alerts/$id';

  /// 하단 탭이 없는 화면(녹음, 기기 등록 등) 위에 여는 알림 상세 (`pushAlertDetail`)
  static String alertOnTop(String id) => '/alert/$id';

  /// 상세 아래가 아니라 목록 바로 아래에 둔다 (뒤로 가면 닫은 알림 상세가 아니라 목록으로).
  static String alertClosed(String id) => '/alerts/closed/$id';
  static const activity = '/activity';
  static const settings = '/settings';
  static const settingsProfile = '/settings/profile';
  static const voice = '/settings/voice';
  static const voiceRecord = '/settings/voice/record';
  static const settingsWifi = '/settings/wifi';
  static const settingsTextSize = '/settings/text-size';
  static const settingsNotifications = '/settings/notifications';
  static const settingsPrivacy = '/settings/privacy';

  /// C6 생활 시간 (F14). 고칠 가구(`RegisteredHousehold`)를 `extra`로 넘긴다.
  static const settingsLife = '/settings/life';

  /// 음성 바로 보내기 (F12): B10 녹음, B11 전달 상태. 하단 탭 없이 홈 위에 연다.
  /// 받을 가구(`RegisteredHousehold`)를 `extra`로 넘긴다.
  static const voicePush = '/voice-push';
  static String voicePushSent(String id) => '/voice-push/sent/$id';

  /// 개발용 화면 목록 (B4 푸시 미리 보기 포함)
  static const dev = '/dev';
  static const devPush = '/dev/push';
}
