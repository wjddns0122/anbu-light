import 'home_state.dart';

/// 홈 화면 값. 나중에 Supabase(I3) 구현으로 바꾼다.
abstract interface class HomeRepository {
  Future<HomeState> fetchHome(String householdId);
}
