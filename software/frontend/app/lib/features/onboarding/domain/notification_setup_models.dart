/// 이 폰이 알림을 받을 준비가 됐는지 (F5)
class NotificationStatus {
  const NotificationStatus({
    required this.allowed,
    required this.channelOn,
    required this.batteryExempt,
    this.canAskAgain = false,
  });

  /// 앱 알림이 켜져 있는지 (Android 13 이상은 직접 허용해야 한다)
  final bool allowed;

  /// "어르신 알림" 채널이 소리를 내는지
  final bool channelOn;

  /// 배터리 최적화에서 뺐는지. 빼지 않아도 알림은 오지만 늦을 수 있다.
  final bool batteryExempt;

  /// 한 번 거절해서 앱이 다시 물을 수 있는지. 두 번 거절하면 휴대폰 설정에서만 켤 수 있다.
  final bool canAskAgain;

  /// 알림이 소리로 오는지
  bool get on => allowed && channelOn;
}
