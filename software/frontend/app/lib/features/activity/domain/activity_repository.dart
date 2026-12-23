import 'activity_models.dart';

abstract interface class ActivityRepository {
  Future<TodayActivity> fetchToday(String? householdId);

  Future<WeekActivity> fetchWeek(String? householdId);
}
