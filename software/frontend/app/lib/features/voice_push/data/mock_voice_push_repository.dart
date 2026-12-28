import 'dart:async';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';

/// 개발용·시험용. 서버 없이 보낸 음성을 메모리에 둔다.
/// [simulate]가 켜져 있으면 읽을 때마다 기기가 받고·틀고·어르신이 누른 것처럼 시각을 채운다.
class MockVoicePushRepository implements VoicePushRepository {
  MockVoicePushRepository({this.simulate = true, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// 개발용 화면 목록(B11)에서 여는 음성
  static const sampleId = 'mock-voice-push';

  final bool simulate;
  final DateTime Function() _clock;

  /// 보낸 음성. 시험은 여기 값을 바꿔 서버가 바뀐 것처럼 한다.
  final pushes = <String, VoicePush>{};

  /// [send]에 들어온 요청 (가구, 경로, WAV, 길이, 틀 시각)
  final sent =
      <
        ({
          String householdId,
          String path,
          Uint8List wav,
          Duration duration,
          DateTime? playAfter,
        })
      >[];

  /// 값이 있으면 [send]·[fetch]가 이것을 던진다
  Object? error;

  /// 값이 있으면 [send]가 이것을 기다린다
  Completer<void>? sending;

  /// 앞서 누른 보내기가 이미 된 것처럼 답한다
  bool already = false;

  /// [fetch]를 부른 횟수
  int fetches = 0;

  @override
  Future<VoicePushSent> send({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
    DateTime? playAfter,
  }) async {
    sent.add((
      householdId: householdId,
      path: path,
      wav: wav,
      duration: duration,
      playAfter: playAfter,
    ));
    await sending?.future;
    if (error case final e?) throw e;
    final now = _clock();
    final id = const Uuid().v4();
    pushes[id] = VoicePush(
      id: id,
      createdAt: now,
      playAfter: playAfter ?? now,
      duration: duration,
      by: '보호자5',
    );
    return (id: id, already: already);
  }

  @override
  Future<VoicePush> fetch(String id) async {
    fetches++;
    if (error case final e?) throw e;
    final now = _clock();
    final push =
        pushes[id] ??
        (id == sampleId
            ? pushes[id] = VoicePush(
                id: id,
                createdAt: now,
                playAfter: now,
                duration: const Duration(seconds: 6),
                by: '보호자5',
              )
            : null);
    if (push == null) throw const VoicePushException('보낸 음성을 찾지 못했어요.');
    return simulate ? _progress(push, now) : push;
  }

  /// 받기 1초, 띵동 2초, 재생, 4초 뒤 버튼
  static VoicePush _progress(VoicePush p, DateTime now) {
    if (p.playAfter.isAfter(now)) return p;
    final delivered = p.playAfter.add(const Duration(seconds: 1));
    final played = delivered.add(const Duration(seconds: 2) + p.duration);
    final heard = played.add(const Duration(seconds: 4));
    DateTime? by(DateTime t) => now.isBefore(t) ? null : t;
    return VoicePush(
      id: p.id,
      createdAt: p.createdAt,
      playAfter: p.playAfter,
      duration: p.duration,
      deliveredAt: by(delivered),
      playedAt: by(played),
      heardAt: by(heard),
      attempts: by(delivered) == null ? 0 : 1,
      by: p.by,
    );
  }
}
