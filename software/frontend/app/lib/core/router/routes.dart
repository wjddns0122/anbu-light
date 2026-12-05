/// 화면 경로. 화면 코드는 문자열 대신 이 값을 쓴다.
abstract final class Routes {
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
  static String alertClosed(String id) => '/alerts/$id/closed';
  static const activity = '/activity';
  static const settings = '/settings';
  static const voice = '/settings/voice';
  static const voiceRecord = '/settings/voice/record';

  /// 개발용 화면 목록 (B4 푸시 미리 보기 포함)
  static const dev = '/dev';
  static const devPush = '/dev/push';
}
