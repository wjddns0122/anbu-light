enum SetupItemState { needsAction, enabled, needsSettings }

class NotificationSetupItem {
  const NotificationSetupItem({
    required this.title,
    required this.detail,
    required this.state,
  });

  final String title;
  final String detail;
  final SetupItemState state;
}

/// 알림 권한·채널·배터리 최적화 상태 (F5). 지금은 mock.
abstract interface class NotificationSetupRepository {
  Future<List<NotificationSetupItem>> fetchItems();
}
