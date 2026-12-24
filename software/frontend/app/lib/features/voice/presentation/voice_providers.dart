import 'dart:typed_data';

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

/// 목소리 파일(최대 640 KB)을 주고받는 시간. 느린 통신을 생각해 읽기보다 길게 둔다.
const voiceTransferTimeout = Duration(seconds: 60);

final voiceActionsProvider = Provider<VoiceActions>(VoiceActions.new);

class VoiceActions {
  const VoiceActions(this._ref);

  final Ref _ref;

  /// [fileName]은 녹음마다 하나다. 실패해서 다시 누르면 같은 이름으로 보낸다.
  Future<void> save({
    required String fileName,
    required Uint8List wav,
    required Duration duration,
  }) async {
    final id = await _householdId();
    if (id == null) throw const VoiceException('기기를 먼저 등록해 주세요.');
    await _ref
        .read(voiceRepositoryProvider)
        .save(
          householdId: id,
          path: '$id/$fileName',
          wav: wav,
          duration: duration,
        )
        .timeout(voiceTransferTimeout);
    _ref.invalidate(familyVoiceProvider);
  }

  /// 고른 가구(등록 중에는 방금 등록한 가구)가 먼저다. 고르지 않았으면 화면에 보인 가구다.
  Future<String?> _householdId() async {
    final selected = _ref.read(selectedHouseholdProvider);
    if (selected != null) return selected;
    final shown = _ref.read(registeredHouseholdProvider).value;
    if (shown != null) return shown.householdId;
    return (await _ref.refresh(
      registeredHouseholdProvider.future,
    ))?.householdId;
  }
}

/// 저장 실패를 보호자가 읽을 글로
String voiceErrorText(Object error) => error is VoiceException
    ? error.message
    : '저장하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.';
