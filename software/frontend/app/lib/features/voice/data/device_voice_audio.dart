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

  Future<VoiceInput> _start(int sampleRate) async {
    final input = await _recorder.startStream(
      RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
      ),
    );
    return VoiceInput(sampleRate: sampleRate, pcm: _untilPaused(input));
  }

  /// 전화가 오거나 다른 앱이 소리를 쓰면 `record`는 알리지 않고 멈춘 채로 있다.
  /// "녹음 중"으로 남지 않게 거기서 끝낸다.
  Stream<Uint8List> _untilPaused(Stream<Uint8List> input) {
    final out = StreamController<Uint8List>();
    StreamSubscription<Uint8List>? sound;
    StreamSubscription<RecordState>? state;
    void end() {
      unawaited(sound?.cancel());
      unawaited(state?.cancel());
      if (!out.isClosed) unawaited(out.close());
    }

    out
      ..onListen = () {
        sound = input.listen(
          out.add,
          onError: (Object _) => end(),
          onDone: end,
        );
        state = _recorder.onStateChanged().listen((s) {
          if (s == RecordState.pause) end();
        }, onError: (Object _) {});
      }
      ..onCancel = end;
    return out.stream;
  }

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
      // 준비하는 동안 멈추면 play가 30초 동안 끝나지 않으므로 먼저 끝난 쪽을 따른다
      await Future.any([
        _player
            .play(BytesSource(wav, mimeType: 'audio/wav'))
            .then((_) => playing.future),
        playing.future,
        // 통화 중이거나 다른 앱에 소리를 빼앗기면 끝났다는 신호가 오지 않는다
      ]).timeout(
        wavDuration(wav) + const Duration(seconds: 5),
        onTimeout: () => _player.stop(),
      );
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
