import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:record/record.dart';

import '../domain/voice_audio.dart';
import '../domain/voice_recording.dart';

/// 폰의 마이크 (`record`). 파일을 남기지 않고 소리를 바로 받는다.
class DeviceVoiceRecorder implements VoiceRecorder {
  final _recorder = AudioRecorder();

  @override
  Future<bool> requestPermission() => _recorder.hasPermission();

  @override
  Future<VoiceInput> start() async {
    try {
      return await _start(voiceSampleRate);
    } catch (_) {
      // Android가 모든 폰에서 보장하는 것은 44.1 kHz뿐이다. 저장할 때 16 kHz로 바꾼다.
      return _start(44100);
    }
  }

  Future<VoiceInput> _start(int sampleRate) async => VoiceInput(
    sampleRate: sampleRate,
    pcm: await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
      ),
    ),
  );

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> dispose() => _recorder.dispose();
}

/// 폰의 스피커 (`audioplayers`)
class DeviceVoicePlayer implements VoicePlayer {
  final _player = AudioPlayer();
  Completer<void>? _playing;

  @override
  Future<void> play(Uint8List wav) async {
    await stop();
    final playing = _playing = Completer<void>();
    final sub = _player.onPlayerComplete.listen((_) => _finish(playing));
    try {
      await _player.play(BytesSource(wav, mimeType: 'audio/wav'));
      await playing.future;
    } finally {
      await sub.cancel();
    }
  }

  void _finish(Completer<void>? c) {
    if (c != null && !c.isCompleted) c.complete();
  }

  @override
  Future<void> stop() async {
    _finish(_playing);
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    _finish(_playing);
    await _player.dispose();
  }
}
