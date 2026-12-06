import 'notification_setup_models.dart';

/// 알림 권한·채널·배터리 최적화 상태 (F5). 지금은 mock.
abstract interface class NotificationSetupRepository {
  Future<List<NotificationSetupItem>> fetchItems();
}
