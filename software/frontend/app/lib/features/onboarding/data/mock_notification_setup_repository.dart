import '../domain/notification_setup_models.dart';
import '../domain/notification_setup_repository.dart';

class MockNotificationSetupRepository implements NotificationSetupRepository {
  const MockNotificationSetupRepository();

  @override
  Future<NotificationStatus> fetchStatus() async => const NotificationStatus(
    allowed: false,
    channelOn: true,
    batteryExempt: false,
  );
}
