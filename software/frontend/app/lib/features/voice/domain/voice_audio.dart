import 'dart:typed_data';

/// 마이크. 소리는 16비트 모노 PCM(리틀 엔디언)으로 온다.
abstract interface class VoiceRecorder {
  /// 마이크 권한. 없으면 묻는다.
  Future<bool> requestPermission();

  Future<VoiceInput> start();
  Future<void> stop();
  Future<void> dispose();
}

class VoiceInput {
  const VoiceInput({required this.sampleRate, required this.pcm});

  final int sampleRate;

  /// 전화 등으로 마이크를 잃으면 끝난다
  final Stream<Uint8List> pcm;
}

abstract interface class VoicePlayer {
  /// 끝까지 들려주거나 [stop]하면 끝난다.
  Future<void> play(Uint8List wav);
  Future<void> stop();
  Future<void> dispose();
}
