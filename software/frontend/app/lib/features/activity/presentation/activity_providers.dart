import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../home/presentation/home_providers.dart';
import '../data/mock_activity_repository.dart';
import '../domain/activity_models.dart';
import '../domain/activity_repository.dart';

final activityRepositoryProvider =
    Provider<ActivityRepository>((ref) => const MockActivityRepository());

// 홈처럼 로그인이 바뀌면 다시 읽고, 화면을 떠나면 버린다.
final todayActivityProvider = FutureProvider.autoDispose<TodayActivity>((ref) {
  ref.watch(authSessionProvider);
  final id = ref.watch(selectedHouseholdProvider);
  return ref
      .watch(activityRepositoryProvider)
      .fetchToday(id)
      .timeout(serverTimeout);
}, retry: noRetry);

final weekActivityProvider = FutureProvider.autoDispose<WeekActivity>((ref) {
  ref.watch(authSessionProvider);
  final id = ref.watch(selectedHouseholdProvider);
  return ref
      .watch(activityRepositoryProvider)
      .fetchWeek(id)
      .timeout(serverTimeout);
}, retry: noRetry);
