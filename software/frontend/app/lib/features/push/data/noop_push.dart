import '../domain/push_service.dart';

/// Firebase 설정(`google-services.json`) 없이 띄울 때 (개발용 빌드, 위젯 시험, Chrome)
class NoopPushMessaging implements PushMessaging {
  const NoopPushMessaging();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream.empty();

  @override
  Stream<String> get openedAlertIds => const Stream.empty();

  @override
  Stream<void> get received => const Stream.empty();

  @override
  Future<bool> showTest() async => false;

  @override
  Future<String?> takeInitialAlertId() async => null;
}

/// Supabase 주소·키 없이 띄울 때
class NoopPushTokenRegistry implements PushTokenRegistry {
  const NoopPushTokenRegistry();

  @override
  Future<void> register(String token) async {}

  @override
  Future<void> unregister(String token) async {}
}
