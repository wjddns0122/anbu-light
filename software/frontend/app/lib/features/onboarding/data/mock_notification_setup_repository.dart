import '../domain/notification_setup.dart';

class MockNotificationSetupRepository implements NotificationSetupRepository {
  const MockNotificationSetupRepository();

  @override
  Future<List<NotificationSetupItem>> fetchItems() async => const [
        NotificationSetupItem(
          title: '알림 허용',
          detail: 'Android 13 이상은 직접 허용해야 해요',
          state: SetupItemState.needsAction,
        ),
        NotificationSetupItem(
          title: '중요 알림 채널',
          detail: '소리·진동, 잠금 화면에 바로 표시',
          state: SetupItemState.enabled,
        ),
        NotificationSetupItem(
          title: '배터리 최적화 예외',
          detail: '앱이 꺼져 있어도 알림을 받아요',
          state: SetupItemState.needsSettings,
        ),
      ];
}
