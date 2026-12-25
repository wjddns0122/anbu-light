/// 푸시 받기 (F5). 보내는 쪽은 백엔드 B6, 약속은 `software/backend/docs/B6_푸시.md` 3절.
library;

/// 폰 쪽 푸시 (FCM). 앱이 켜져 있을 때 온 푸시는 구현이 알아서 알림으로 띄운다.
abstract interface class PushMessaging {
  /// 알림 권한을 묻는다 (Android 13 이상). 허용됐으면 true.
  Future<bool> requestPermission();

  /// 이 폰의 푸시 토큰. 받을 수 없으면 null.
  Future<String?> token();

  /// 토큰이 바뀔 때마다 새 토큰
  Stream<String> get tokenRefreshes;

  /// 알림을 눌러 앱을 열었을 때 그 알림의 `alert_id`
  Stream<String> get openedAlertIds;

  /// 앱이 켜져 있을 때 푸시가 왔다. 화면을 바로 다시 읽는다.
  Stream<void> get received;

  /// 이 폰에 시험 알림을 띄운다 (서버를 거치지 않는다). 띄울 수 없으면 false.
  Future<bool> showTest();

  /// 꺼져 있던 앱을 알림을 눌러 열었으면 그 `alert_id` (한 번만 준다)
  Future<String?> takeInitialAlertId();
}

/// 서버에 이 폰의 토큰을 등록한다 (`register_push_token`·`unregister_push_token`).
abstract interface class PushTokenRegistry {
  Future<void> register(String token);

  Future<void> unregister(String token);
}

/// 푸시 `data`에서 열 알림의 id를 꺼낸다. 없거나 비었으면 null.
String? alertIdOf(Map<String, dynamic> data) {
  final id = data['alert_id'];
  return id is String && id.isNotEmpty ? id : null;
}
