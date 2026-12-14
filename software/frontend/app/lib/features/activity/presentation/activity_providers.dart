import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/home_providers.dart';
import '../data/mock_activity_repository.dart';
import '../domain/activity_models.dart';
import '../domain/activity_repository.dart';

final activityRepositoryProvider =
    Provider<ActivityRepository>((ref) => const MockActivityRepository());

final todayActivityProvider = FutureProvider<TodayActivity>((ref) {
  final id = ref.watch(selectedHouseholdProvider);
  return ref.watch(activityRepositoryProvider).fetchToday(id);
});

final weekActivityProvider = FutureProvider<WeekActivity>((ref) {
  final id = ref.watch(selectedHouseholdProvider);
  return ref.watch(activityRepositoryProvider).fetchWeek(id);
});
