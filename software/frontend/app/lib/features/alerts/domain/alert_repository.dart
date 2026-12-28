import 'alert_models.dart';

abstract interface class AlertRepository {
  Future<AlertList> fetchAlerts();

  Future<AlertDetail> fetchDetail(String alertId);

  /// 보호자가 알림을 봤다고 남긴다 (확인함). 알림은 닫지 않는다.
  Future<void> acknowledge(String alertId);

  /// 기관 담당자에게 방문을 부탁한다. 알림은 닫지 않는다.
  Future<void> requestVisit(String alertId);

  /// 보호자가 고른 답으로 알림을 닫는다.
  Future<void> close(String alertId, CloseReason reason);

  Future<ClosedAlert> fetchClosed(String alertId);

  Future<List<PushPreview>> fetchPushPreviews();
}

/// 서버가 받았지만 처리하지 못한 요청. [message]를 그대로 보인다.
/// 서버에 닿지 못한 경우(인터넷)는 이 예외가 아니다.
class AlertActionException implements Exception {
  const AlertActionException(this.message);

  final String message;

  @override
  String toString() => 'AlertActionException: $message';
}
