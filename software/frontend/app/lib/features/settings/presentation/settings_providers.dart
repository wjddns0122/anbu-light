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

  Future<void> setNotifications(bool on) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(notificationsOn: on));
    await ref.read(settingsRepositoryProvider).setNotifications(on: on);
  }

  Future<void> setNightSound(bool on) async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(nightSoundOn: on));
    await ref.read(settingsRepositoryProvider).setNightSound(on: on);
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsController, SettingsData>(
      SettingsController.new,
    );
