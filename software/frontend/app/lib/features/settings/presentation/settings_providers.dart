import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_settings_repository.dart';
import '../domain/settings_models.dart';
import '../domain/settings_repository.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => const MockSettingsRepository(),
);

class SettingsController extends AsyncNotifier<SettingsData> {
  @override
  Future<SettingsData> build() {
    ref.watch(authSessionProvider); // 로그아웃하면 다시 불러옴
    return ref.watch(settingsRepositoryProvider).fetchSettings();
  }

  Future<void> setNotifications(bool on) => _save(
    (s) => s.copyWith(notificationsOn: on),
    (repo) => repo.setNotifications(on: on),
  );

  Future<void> setNightSound(bool on) => _save(
    (s) => s.copyWith(nightSoundOn: on),
    (repo) => repo.setNightSound(on: on),
  );

  /// 스위치는 바로 바꿔 보여 주고, 저장에 실패하면 원래 값으로 되돌린 뒤
  /// 오류를 다시 던진다 (화면이 안내한다).
  Future<void> _save(
    SettingsData Function(SettingsData) change,
    Future<void> Function(SettingsRepository) send,
  ) async {
    final before = state.value;
    if (before == null) return;
    state = AsyncData(change(before));
    try {
      await send(ref.read(settingsRepositoryProvider));
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsController, SettingsData>(
      SettingsController.new,
    );
