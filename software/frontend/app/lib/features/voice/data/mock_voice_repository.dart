import 'dart:async';
import 'dart:typed_data';

import '../domain/voice_audio.dart';
import '../domain/voice_models.dart';
import '../domain/voice_recording.dart';
import '../domain/voice_repository.dart';

/// 개발용
class MockVoiceRepository implements VoiceRepository {
  const MockVoiceRepository();

  @override
  Future<List<VoiceMessage>> fetchMessages(String householdId) async => [
    VoiceMessage(
      path: '$householdId/2.wav',
      createdAt: DateTime.utc(2026, 12, 5, 5, 20),
      duration: const Duration(seconds: 6),
      by: '보호자5',
    ),
    VoiceMessage(
      path: '$householdId/1.wav',
      createdAt: DateTime.utc(2026, 12, 5, 5, 12),
      duration: const Duration(seconds: 7),
      by: '보호자5',
    ),
  ];

  @override
  Future<Uint8List> download(String path) async =>
      (VoiceRecording(voiceSampleRate)..add(_tone(6000))).toWav();

  @override
  Future<void> save({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
  }) async {}
}

/// 개발용 마이크. 0.1초마다 가짜 소리를 준다.
class MockVoiceRecorder implements VoiceRecorder {
  const MockVoiceRecorder();

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<VoiceInput> start() async => VoiceInput(
    sampleRate: voiceSampleRate,
    pcm: Stream.periodic(
      const Duration(milliseconds: 100),
      (i) => _tone(100, 2000 + (i * 37 % 10) * 1500),
    ),
  );

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class MockVoicePlayer implements VoicePlayer {
  const MockVoicePlayer();

  @override
  Future<void> play(Uint8List wav) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// 200 Hz 네모파
Uint8List _tone(int milliseconds, [int loudness = 8000]) {
  final n = voiceSampleRate * milliseconds ~/ 1000;
  final data = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    data.setInt16(
      i * 2,
      i ~/ 40 % 2 == 0 ? loudness : -loudness,
      Endian.little,
    );
  }
  return data.buffer.asUint8List();
}
