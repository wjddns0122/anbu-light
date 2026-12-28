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

  /// 방금 읽은 값에서 [change]한 것을 저장하고 돌려준다. 다섯 값을 함께 저장하므로,
  /// 화면의 옛 값이 남이 방금 바꾼 것(외출 등)을 되돌리지 않게 다시 읽는다.
  Future<LifeSettings> edit(
    String householdId,
    LifeSettings Function(LifeSettings latest) change,
  ) async {
    final latest = await _ref
        .read(lifeSettingsRepositoryProvider)
        .fetch(householdId)
        .timeout(serverTimeout);
    final value = change(latest);
    await save(householdId, value);
    return value;
  }

  /// 홈 "집에 오셨어요 · 부재 끝내기". 다른 값은 그대로 두고 외출만 끝낸다.
  Future<void> endAway(String householdId) =>
      edit(householdId, (s) => s.copyWith(clearAway: true));
}

/// 생활 시간 화면(C6)이 보는 지금 시각. 시험에서 바꾼다.
final lifeSettingsClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

final lifeSettingsActionsProvider = Provider<LifeSettingsActions>(
  LifeSettingsActions.new,
);

/// 저장 실패를 보호자가 읽을 글로
String lifeSettingsErrorText(Object e) => e is LifeSettingsException
    ? e.message
    : '저장하지 못했어요. 인터넷 연결을 확인하고 다시 눌러 주세요.';
