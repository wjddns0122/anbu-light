import 'dart:typed_data';

import 'voice_push_models.dart';

/// 보낸 결과. [already]면 앞서 누른 보내기가 이미 돼 있어 그 음성을 쓴 것이다.
typedef VoicePushSent = ({String id, bool already});

abstract interface class VoicePushRepository {
  /// WAV를 [path]에 올리고 그 가구의 기기로 보낸다.
  /// [playAfter]가 null이면 받자마자 튼다.
  /// 같은 [path]로 다시 불러도 두 번 보내지 않는다 (응답을 못 받고 다시 누른 경우).
  Future<VoicePushSent> send({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
    DateTime? playAfter,
  });

  Future<VoicePush> fetch(String id);
}

/// 보내기·읽기 실패. [message]는 보호자가 읽을 글이다.
class VoicePushException implements Exception {
  const VoicePushException(this.message);

  final String message;

  @override
  String toString() => 'VoicePushException($message)';
}
