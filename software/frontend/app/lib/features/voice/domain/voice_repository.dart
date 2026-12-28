import 'dart:typed_data';

import 'voice_models.dart';

/// 목소리 파일(최대 640 KB)을 주고받는 시간. 느린 통신을 생각해 읽기보다 길게 둔다.
const voiceTransferTimeout = Duration(seconds: 60);

abstract interface class VoiceRepository {
  /// 최근에 저장한 것부터
  Future<List<VoiceMessage>> fetchMessages(String householdId);

  Future<Uint8List> download(String path);

  /// WAV를 [path]에 올리고 그 가구의 지금 목소리로 남긴다.
  /// 같은 [path]로 다시 불러도 안전하다 (응답을 못 받고 다시 누른 경우).
  Future<void> save({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
  });
}

/// 저장 실패. [message]는 보호자가 읽을 글이다.
class VoiceException implements Exception {
  const VoiceException(this.message);

  final String message;

  @override
  String toString() => 'VoiceException($message)';
}
