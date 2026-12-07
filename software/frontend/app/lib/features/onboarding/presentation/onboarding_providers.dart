import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_notification_setup_repository.dart';
import '../domain/notification_setup_models.dart';
import '../domain/notification_setup_repository.dart';

final notificationSetupRepositoryProvider =
    Provider<NotificationSetupRepository>(
      (ref) => const MockNotificationSetupRepository(),
    );

// 보호자마다 다르므로 로그인 상태가 바뀌면 다시 불러온다.
final notificationSetupProvider = FutureProvider<List<NotificationSetupItem>>((
  ref,
) {
  ref.watch(authSessionProvider);
  return ref.watch(notificationSetupRepositoryProvider).fetchItems();
});
