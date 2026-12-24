import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../activity/presentation/activity_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../home/presentation/home_providers.dart';
import '../data/mock_life_settings_repository.dart';
import '../domain/life_settings.dart';
import '../domain/life_settings_repository.dart';

final lifeSettingsRepositoryProvider = Provider<LifeSettingsRepository>(
  (ref) => MockLifeSettingsRepository(),
);

/// 가구의 생활 시간. 로그인이 바뀌면 다시 읽고, 보는 화면이 없으면 버린다.
final lifeSettingsProvider = FutureProvider.autoDispose
    .family<LifeSettings, String>((ref, householdId) {
      ref.watch(authSessionProvider);
      return ref
          .watch(lifeSettingsRepositoryProvider)
          .fetch(householdId)
          .timeout(serverTimeout);
    }, retry: noRetry);

/// C6: 보고 있는 가구(홈과 같은 가구)와 그 생활 시간
final shownLifeSettingsProvider =
    FutureProvider.autoDispose<(String, LifeSettings)>((ref) async {
      final home = await ref.watch(homeStateProvider.future);
      final settings = await ref.watch(
        lifeSettingsProvider(home.householdId).future,
      );
      return (home.householdId, settings);
    }, retry: noRetry);

class LifeSettingsActions {
  LifeSettingsActions(this._ref);

  final Ref _ref;

  /// 저장한 값은 홈(확인 시작·외출)과 활동(주무시는 시간)에도 보이므로 함께 다시 읽는다.
  Future<void> save(String householdId, LifeSettings value) async {
    try {
      await _ref
          .read(lifeSettingsRepositoryProvider)
          .save(householdId, value)
          .timeout(serverTimeout);
    } finally {
      _ref.invalidate(lifeSettingsProvider(householdId));
      _ref.invalidate(homeStateProvider);
      _ref.invalidate(todayActivityProvider);
    }
  }

  /// 홈 "집에 오셨어요 · 부재 끝내기". 다른 값은 그대로 두고 외출만 끝낸다.
  Future<void> endAway(String householdId, LifeSettings current) =>
      save(householdId, current.copyWith(clearAway: true));
}

final lifeSettingsActionsProvider = Provider<LifeSettingsActions>(
  LifeSettingsActions.new,
);

/// 저장 실패를 보호자가 읽을 글로
String lifeSettingsErrorText(Object e) => e is LifeSettingsException
    ? e.message
    : '저장하지 못했어요. 인터넷 연결을 확인하고 다시 눌러 주세요.';
