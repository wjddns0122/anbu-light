import '../../../core/platform/system_settings.dart';
import '../domain/notification_setup_models.dart';
import '../domain/notification_setup_repository.dart';

/// 폰의 실제 상태를 읽는다 (`MainActivity.kt`의 `notificationStatus`).
class DeviceNotificationSetupRepository implements NotificationSetupRepository {
  const DeviceNotificationSetupRepository();

  @override
  Future<NotificationStatus> fetchStatus() async {
    final s = await systemSettingsChannel.invokeMapMethod<String, bool>(
      'notificationStatus',
    );
    return NotificationStatus(
      allowed: s?['allowed'] ?? false,
      channelOn: s?['channel'] ?? false,
      batteryExempt: s?['battery'] ?? false,
      canAskAgain: s?['askAgain'] ?? false,
    );
  }
}
