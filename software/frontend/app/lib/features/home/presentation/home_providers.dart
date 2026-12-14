import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_home_repository.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';

final homeRepositoryProvider = Provider<HomeRepository>(
  (ref) => const MockHomeRepository(),
);

/// 보호자가 보고 있는 가구. 개발용 화면 목록에서 바꿀 수 있다.
class SelectedHousehold extends Notifier<String> {
  @override
  String build() {
    ref.watch(authSessionProvider); // 로그아웃하면 처음 가구로
    return MockHomeRepository.normalId;
  }

  void select(String householdId) => state = householdId;
}

final selectedHouseholdProvider = NotifierProvider<SelectedHousehold, String>(
  SelectedHousehold.new,
);

final homeStateProvider = FutureProvider<HomeState>((ref) {
  final id = ref.watch(selectedHouseholdProvider);
  return ref.watch(homeRepositoryProvider).fetchHome(id);
});
