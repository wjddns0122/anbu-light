import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../device_registration/domain/registration_models.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../data/mock_voice_push_repository.dart';
import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';

final voicePushRepositoryProvider = Provider<VoicePushRepository>(
  (ref) => MockVoicePushRepository(),
);

/// 지금 시각. 시험에서 바꾼다 (밤 판단, 전달 단계, 2분 지켜보기).
final voicePushClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// 전달 상태 화면이 행을 다시 읽는 간격과 지켜보는 시간 (F12 약속)
const voicePushPollEvery = Duration(seconds: 1);
const voicePushWatchFor = Duration(minutes: 2);

/// 전달 상태 화면(B11)의 값
class VoicePushWatch {
  const VoicePushWatch({
    required this.push,
    required this.watching,
    this.stale = false,
  });

  final VoicePush push;

  /// 아직 1초마다 다시 읽고 있는지. 2분이 지났거나 더 바뀌지 않을 단계면 멈춘다.
  final bool watching;

  /// 마지막 다시 읽기가 실패해 지금과 다를 수 있는지
  final bool stale;
}

/// 보낸 음성 하나를 1초마다 다시 읽는다 (최대 2분). 화면을 떠나면 멈춘다.
/// 2분이 지난 뒤에는 화면을 다시 열거나 [VoicePushWatcher.restart]로 다시 지켜본다.
final voicePushWatchProvider = AsyncNotifierProvider.autoDispose
    .family<VoicePushWatcher, VoicePushWatch, String>(
      VoicePushWatcher.new,
      retry: noRetry,
    );

class VoicePushWatcher extends AsyncNotifier<VoicePushWatch> {
  VoicePushWatcher(this.id);

  final String id;
  Timer? _next;

  /// 마지막으로 읽은 값. 다시 지켜보기 시작한 읽기가 실패하면 이것을 두고 이어서 본다.
  VoicePush? _last;
  late DateTime _until;

  /// 다시 지켜볼 때마다 늘린다. 앞 차례에서 늦게 온 대답은 버린다.
  int _round = 0;

  DateTime _now() => ref.read(voicePushClockProvider)();

  @override
  Future<VoicePushWatch> build() async {
    final round = ++_round;
    _next?.cancel();
    ref.onDispose(() {
      _round++;
      _next?.cancel();
    });
    _until = _now().add(voicePushWatchFor);
    final VoicePush push;
    try {
      push = await _read();
    } catch (e) {
      final last = _last;
      if (last == null || e is VoicePushException) rethrow;
      if (round != _round) return VoicePushWatch(push: last, watching: false);
      return _schedule(last, round, stale: true);
    }
    if (round != _round) return VoicePushWatch(push: push, watching: false);
    return _schedule(push, round);
  }

  Future<VoicePush> _read() =>
      ref.read(voicePushRepositoryProvider).fetch(id).timeout(serverTimeout);

  VoicePushWatch _schedule(VoicePush push, int round, {bool stale = false}) {
    _last = push;
    final now = _now();
    // 읽지 못한 동안 서버가 바뀌었을 수 있으므로, 옛 값으로 끝났다고 정하지 않는다
    final watching = (stale || !push.settledAt(now)) && now.isBefore(_until);
    if (watching) _next = Timer(voicePushPollEvery, () => _poll(round));
    return VoicePushWatch(push: push, watching: watching, stale: stale);
  }

  /// 앞 요청이 끝난 뒤에 다음 요청을 보낸다 (느린 통신에서 쌓이지 않게).
  Future<void> _poll(int round) async {
    final last = state.value;
    if (last == null || round != _round) return;
    VoicePush? push;
    try {
      push = await _read();
    } catch (_) {
      push = null; // 받아 둔 값을 두고 다음에 다시 읽는다
    }
    if (round != _round) return;
    state = AsyncData(_schedule(push ?? last.push, round, stale: push == null));
  }

  /// 처음부터 다시 2분 동안 지켜본다.
  void restart() => ref.invalidateSelf();
}

final voicePushActionsProvider = Provider<VoicePushActions>(
  VoicePushActions.new,
);

class VoicePushActions {
  const VoicePushActions(this._ref);

  final Ref _ref;

  /// [fileName]은 녹음마다 하나다.
  /// 실패해서 다시 누르면 같은 이름으로 보내 두 번 틀지 않게 한다.
  Future<VoicePushSent> send({
    required String householdId,
    required String fileName,
    required Uint8List wav,
    required Duration duration,
    DateTime? playAfter,
  }) => _ref
      .read(voicePushRepositoryProvider)
      .send(
        householdId: householdId,
        path: '$householdId/$fileName',
        wav: wav,
        duration: duration,
        playAfter: playAfter,
      );

  /// 화면을 열 때 받을 가구를 몰랐으면 다시 읽는다.
  Future<RegisteredHousehold> readHome() async {
    final home = await _ref.refresh(registeredHouseholdProvider.future);
    if (home == null) throw const VoicePushException('기기를 먼저 등록해 주세요.');
    return home;
  }
}

/// 보내기 실패를 보호자가 읽을 글로
String voicePushErrorText(Object error) => error is VoicePushException
    ? error.message
    : '보냈는지 확인하지 못했어요. 인터넷 연결을 확인하고 보내기를 다시 눌러 주세요. 두 번 틀지는 않아요.';
