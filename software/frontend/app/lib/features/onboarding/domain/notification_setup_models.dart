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
