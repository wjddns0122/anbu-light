import 'alert_models.dart';

abstract interface class AlertRepository {
  Future<AlertList> fetchAlerts();

  Future<AlertDetail> fetchDetail(String alertId);

  /// 보호자가 고른 답으로 알림을 닫는다.
  Future<void> close(String alertId, CloseReason reason);

  Future<ClosedAlert> fetchClosed(String alertId);

  Future<List<PushPreview>> fetchPushPreviews();
}
