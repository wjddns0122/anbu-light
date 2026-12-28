import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../domain/push_service.dart';

/// B6가 보내는 알림 채널. `AndroidManifest.xml`의 기본 채널 meta-data와 같은 값이다.
const alertChannel = AndroidNotificationChannel(
  'anbu_alerts',
  '어르신 알림',
  description: '비상 버튼, 응답 없음, 온도, 연결 끊김',
  importance: Importance.high,
);

/// FCM 푸시. 앱이 꺼져 있거나 뒤에 있으면 Android가 `notification`을 바로 띄우고,
/// 켜져 있을 때(`onMessage`)는 Android가 띄우지 않으므로 여기서 같은 채널에 띄운다.
class FcmPushMessaging implements PushMessaging {
  FcmPushMessaging._(this._fcm, this._local);

  final FirebaseMessaging _fcm;
  final FlutterLocalNotificationsPlugin _local;
  final _opened = StreamController<String>.broadcast();
  final _received = StreamController<void>.broadcast();

  /// `Firebase.initializeApp()` 뒤에 부른다.
  static Future<FcmPushMessaging> start() async {
    final self = FcmPushMessaging._(
      FirebaseMessaging.instance,
      FlutterLocalNotificationsPlugin(),
    );
    await self._local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_stat_notify'),
      ),
      // 앱이 켜져 있을 때 띄운 알림을 누름
      onDidReceiveNotificationResponse: (r) => self._open(r.payload),
    );
    await self._local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(alertChannel);

    FirebaseMessaging.onMessage.listen(self._showForeground);
    // 뒤에 있던 앱을 알림을 눌러 엶
    FirebaseMessaging.onMessageOpenedApp.listen(
      (m) => self._open(alertIdOf(m.data)),
    );
    return self;
  }

  void _open(String? alertId) {
    if (alertId != null) _opened.add(alertId);
  }

  Future<void> _showForeground(RemoteMessage m) async {
    _received.add(null);
    final n = m.notification;
    if (n == null) return;
    final alertId = alertIdOf(m.data);
    await _local.show(
      id: (alertId ?? m.messageId ?? '').hashCode,
      title: n.title,
      body: n.body,
      notificationDetails: _details,
      payload: alertId,
    );
  }

  static final _details = NotificationDetails(
    android: AndroidNotificationDetails(
      alertChannel.id,
      alertChannel.name,
      channelDescription: alertChannel.description,
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  @override
  Future<bool> showTest() async {
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (!(await android?.areNotificationsEnabled() ?? false)) return false;
    // 앱 알림은 켜져 있어도 "어르신 알림"만 꺼 두면 아무것도 뜨지 않는다
    final channels = await android?.getNotificationChannels() ?? const [];
    if (channels.any(
      (c) => c.id == alertChannel.id && c.importance == Importance.none,
    )) {
      return false;
    }
    await _local.show(
      id: 0,
      title: '시험 알림',
      body: '어르신 소식이 있으면 이렇게 알려 드려요.',
      notificationDetails: _details,
    );
    return true;
  }

  @override
  Future<bool> requestPermission() async {
    final s = await _fcm.requestPermission();
    return s.authorizationStatus == AuthorizationStatus.authorized ||
        s.authorizationStatus == AuthorizationStatus.provisional;
  }

  // firebase_messaging 17.2가 getToken·onTokenRefresh를 register()·onRegistered로
  // 바꾸라고 하지만, 그쪽은 FCM 토큰이 아니라 설치 ID(FID)를 준다. B6 발송 함수는
  // FCM HTTP v1의 `token`으로 보내므로(B6_푸시.md 3절) 토큰 방식을 그대로 쓴다.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _fcm.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _fcm.onTokenRefresh;

  @override
  Stream<String> get openedAlertIds => _opened.stream;

  @override
  Stream<void> get received => _received.stream;

  @override
  Future<String?> takeInitialAlertId() async {
    // 꺼진 앱을 FCM 알림을 눌러 엶
    final m = await _fcm.getInitialMessage();
    if (m != null) return alertIdOf(m.data);
    // 켜져 있을 때 띄운 알림을, 앱을 끈 뒤에 눌러 엶
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      final id = launch!.notificationResponse?.payload;
      return id != null && id.isNotEmpty ? id : null;
    }
    return null;
  }
}
