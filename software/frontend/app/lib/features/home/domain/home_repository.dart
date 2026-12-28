import 'home_state.dart';

/// 홈 화면 값 (F3, I3 3절).
abstract interface class HomeRepository {
  /// [householdId]가 null이거나 내 가구가 아니면 내 가구 가운데
  /// 가장 급한 가구(`status_rank` 순서)를 보인다.
  Future<HomeState> fetchHome(String? householdId);
}

/// 로그인한 사람에게 연결된 가구가 없다 (기기 등록 전).
class NoHouseholdException implements Exception {
  const NoHouseholdException();

  @override
  String toString() => 'NoHouseholdException';
}
