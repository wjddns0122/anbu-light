import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../../home/domain/home_repository.dart';
import '../../home/presentation/home_providers.dart';
import '../data/mock_voice_repository.dart';
import '../domain/voice_audio.dart';
import '../domain/voice_models.dart';
import '../domain/voice_repository.dart';

final voiceRepositoryProvider = Provider<VoiceRepository>(
  (ref) => const MockVoiceRepository(),
);

/// 폰에서는 `main.dart`가 실제 마이크·스피커로 바꾼다. 화면마다 새로 만들고 화면이 닫는다.
final voiceRecorderProvider = Provider<VoiceRecorder Function()>(
  (ref) => MockVoiceRecorder.new,
);
final voicePlayerProvider = Provider<VoicePlayer Function()>(
  (ref) => MockVoicePlayer.new,
);

/// 보고 있는 가구의 목소리
final familyVoiceProvider = FutureProvider.autoDispose<FamilyVoice>((
  ref,
) async {
  final repo = ref.watch(voiceRepositoryProvider);
  final home = await ref.watch(registeredHouseholdProvider.future);
  if (home == null) throw const NoHouseholdException();
  return FamilyVoice(
    alias: home.alias,
    messages: await repo.fetchMessages(home.householdId).timeout(serverTimeout),
  );
}, retry: noRetry);

/// 저장한 목소리 파일
final voiceFileProvider = FutureProvider.autoDispose.family<Uint8List, String>(
  (ref, path) => ref
      .watch(voiceRepositoryProvider)
      .download(path)
      .timeout(voiceTransferTimeout),
  retry: noRetry,
);

final voiceActionsProvider = Provider<VoiceActions>(VoiceActions.new);

class VoiceActions {
  const VoiceActions(this._ref);

  final Ref _ref;

  /// [fileName]은 녹음마다 하나다. 실패해서 다시 누르면 같은 이름으로 보낸다.
  Future<void> save({
    required String householdId,
    required String fileName,
    required Uint8List wav,
    required Duration duration,
  }) async {
    await _ref
        .read(voiceRepositoryProvider)
        .save(
          householdId: householdId,
          path: '$householdId/$fileName',
          wav: wav,
          duration: duration,
        );
    _ref.invalidate(familyVoiceProvider);
  }

  /// 고른 가구(등록 중에는 방금 등록한 가구)가 먼저다. 고르지 않았으면 화면에 보인 가구다.
  String? get shownHouseholdId =>
      _ref.read(selectedHouseholdProvider) ??
      _ref.read(registeredHouseholdProvider).value?.householdId;

  /// 화면을 열 때 가구를 읽지 못했으면 다시 읽는다.
  Future<String> readHouseholdId() async =>
      shownHouseholdId ??
      (await _ref.refresh(registeredHouseholdProvider.future))?.householdId ??
      (throw const VoiceException('기기를 먼저 등록해 주세요.'));
}

/// 앱이 화면에 없는지. 권한 창이 떠 있는 동안(inactive)은 있는 것으로 본다.
bool get appHidden => switch (WidgetsBinding.instance.lifecycleState) {
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => true,
  _ => false,
};

/// 저장 실패를 보호자가 읽을 글로
String voiceErrorText(Object error) => error is VoiceException
    ? error.message
    : '저장하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.';
