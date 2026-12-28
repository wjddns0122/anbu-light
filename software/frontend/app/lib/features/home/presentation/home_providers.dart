import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/mock_home_repository.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';

final homeRepositoryProvider = Provider<HomeRepository>(
  (ref) => const MockHomeRepository(),
);

/// 보호자가 보고 있는 가구. null이면 내 가구 가운데 가장 급한 가구다.
/// 개발용 화면 목록에서 바꿀 수 있다.
class SelectedHousehold extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authSessionProvider); // 로그아웃하면 처음으로
    return null;
  }

  void select(String householdId) => state = householdId;
}

final selectedHouseholdProvider = NotifierProvider<SelectedHousehold, String?>(
  SelectedHousehold.new,
);

// 로그인이 바뀌면 다시 읽고, 화면을 떠나면 버린다. 다음에 로그인한 사람에게
// 앞사람의 홈이 보이지 않게 한다.
final homeStateProvider = FutureProvider.autoDispose<HomeState>((ref) {
  ref.watch(authSessionProvider);
  final id = ref.watch(selectedHouseholdProvider);
  return ref.watch(homeRepositoryProvider).fetchHome(id).timeout(serverTimeout);
}, retry: noRetry);
