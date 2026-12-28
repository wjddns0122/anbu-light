import 'notification_setup_models.dart';

abstract interface class NotificationSetupRepository {
  Future<NotificationStatus> fetchStatus();
}
