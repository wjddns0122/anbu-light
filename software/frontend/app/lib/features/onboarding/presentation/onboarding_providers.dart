import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../data/mock_notification_setup_repository.dart';
import '../domain/notification_setup_models.dart';
import '../domain/notification_setup_repository.dart';

final notificationSetupRepositoryProvider =
    Provider<NotificationSetupRepository>(
      (ref) => const MockNotificationSetupRepository(),
    );

/// 휴대폰 설정에서 바꾸고 돌아오면 다시 읽는다.
final notificationStatusProvider =
    FutureProvider.autoDispose<NotificationStatus>((ref) {
      final listener = AppLifecycleListener(onResume: ref.invalidateSelf);
      ref.onDispose(listener.dispose);
      return ref.watch(notificationSetupRepositoryProvider).fetchStatus();
    }, retry: noRetry);
