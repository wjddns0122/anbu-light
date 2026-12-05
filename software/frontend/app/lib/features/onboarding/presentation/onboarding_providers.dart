import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_notification_setup_repository.dart';
import '../domain/notification_setup.dart';

final notificationSetupRepositoryProvider =
    Provider<NotificationSetupRepository>(
  (ref) => const MockNotificationSetupRepository(),
);

final notificationSetupProvider = FutureProvider<List<NotificationSetupItem>>(
  (ref) => ref.watch(notificationSetupRepositoryProvider).fetchItems(),
);
