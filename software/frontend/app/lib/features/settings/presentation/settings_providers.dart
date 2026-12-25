import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/mock_settings_repository.dart';
import '../domain/settings_models.dart';
import '../domain/settings_repository.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => MockSettingsRepository(),
);

// 사람마다 다르므로 로그인이 바뀌면 다시 읽고, 화면을 떠나면 버린다.
final myProfileProvider = FutureProvider.autoDispose<MyProfile>((ref) {
  ref.watch(authSessionProvider);
  return ref
      .watch(settingsRepositoryProvider)
      .fetchProfile()
      .timeout(serverTimeout);
}, retry: noRetry);

final householdAliasesProvider =
    FutureProvider.autoDispose<Map<String, String>>((ref) {
      ref.watch(authSessionProvider);
      return ref
          .watch(settingsRepositoryProvider)
          .fetchHouseholdAliases()
          .timeout(serverTimeout);
    }, retry: noRetry);

final guardianCountProvider = FutureProvider.autoDispose.family<int, String>((
  ref,
  householdId,
) {
  ref.watch(authSessionProvider);
  return ref
      .watch(settingsRepositoryProvider)
      .countGuardians(householdId)
      .timeout(serverTimeout);
}, retry: noRetry);

/// 바뀐 것만 보낸다. 하나만 저장되고 실패해도 다시 누르면 이어진다.
class ProfileActions {
  ProfileActions(this._ref);

  final Ref _ref;

  Future<void> save(
    MyProfile before, {
    required String name,
    required String? phone,
  }) async {
    final repo = _ref.read(settingsRepositoryProvider);
    try {
      if (name != before.name) {
        await repo.updateName(name).timeout(serverTimeout);
      }
      if (phone != before.phone) {
        await repo.updatePhone(phone).timeout(serverTimeout);
      }
    } finally {
      _ref.invalidate(myProfileProvider);
    }
  }
}

final profileActionsProvider = Provider<ProfileActions>(ProfileActions.new);

String profileErrorText(Object e) =>
    e is SettingsException ? e.message : '저장하지 못했어요. 인터넷 연결을 확인하고 다시 눌러 주세요.';
