import 'dart:math';
import 'dart:typed_data';

/// 기기가 받는 형식 (I3 8절): 16 kHz 모노 16비트 WAV, 20초 이내
const voiceSampleRate = 16000;
const voiceLimit = Duration(seconds: 20);

/// 기기는 가장 큰 소리가 이보다 작은 음성을 받지 않는다 (펌웨어 `family_voice.h`의
/// `peak < 100`). 16비트 PCM 크기다.
const voiceMinPeak = 100;
const _wavHeader = 44;

/// 녹음 중인 소리. 폰이 16 kHz를 주지 않아도 저장할 때 바꾼다.
/// [limit]까지만 담는다 (가족 음성 20초, 음성 바로 보내기 30초).
class VoiceRecording {
  VoiceRecording(this.sampleRate, {this.limit = voiceLimit})
    : _samples = Int16List(sampleRate * limit.inSeconds);

  final int sampleRate;
  final Duration limit;
  final Int16List _samples;
  int _length = 0;

  /// 앞 조각의 끝에 남은 바이트 (조각이 샘플 가운데서 잘린 경우)
  int? _half;

  void add(Uint8List pcm) {
    for (final byte in pcm) {
      final low = _half;
      if (low == null) {
        _half = byte;
        continue;
      }
      _half = null;
      if (isFull) return;
      _samples[_length++] = (byte << 8 | low).toSigned(16);
    }
  }

  bool get isFull => _length == _samples.length;

  Duration get duration => Duration(milliseconds: _length * 1000 ~/ sampleRate);

  /// 소리가 거의 없는지 (마이크가 막혔거나 너무 멀리서 말함)
  bool get isQuiet {
    var peak = 0;
    for (var i = 0; i < _length; i++) {
      peak = max(peak, _samples[i].abs());
    }
    return peak < 32768 * 0.02;
  }

  /// [limit]을 [bars]칸으로 나눈 소리 크기 0~1. 아직 녹음하지 않은 칸은 0이다.
  List<double> levels(int bars) => _levels(_samples, bars);

  /// 지금까지 채운 칸 수
  int filledBars(int bars) => (_length * bars / _samples.length).ceil();

  Uint8List toWav() {
    final pcm = _resample(
      Int16List.sublistView(_samples, 0, _length),
      sampleRate,
    );
    final data = ByteData(_wavHeader + pcm.length * 2);
    void text(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        data.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    text(0, 'RIFF');
    data.setUint32(4, data.lengthInBytes - 8, Endian.little);
    text(8, 'WAVEfmt ');
    data
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little) // PCM
      ..setUint16(22, 1, Endian.little) // 모노
      ..setUint32(24, voiceSampleRate, Endian.little)
      ..setUint32(28, voiceSampleRate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    data.setUint32(40, pcm.length * 2, Endian.little);
    for (var i = 0; i < pcm.length; i++) {
      data.setInt16(_wavHeader + i * 2, pcm[i], Endian.little);
    }
    return data.buffer.asUint8List();
  }
}

/// 기기는 이보다 작은 소리만 있는 파일을 받지 않는다 (펌웨어 `family_voice.h`의 peak < 100)
bool isSilentWav(Uint8List wav) {
  final data = ByteData.sublistView(wav, _wavHeader);
  for (var i = 0; i + 1 < data.lengthInBytes; i += 2) {
    if (data.getInt16(i, Endian.little).abs() >= 100) return false;
  }
  return true;
}

/// 이 앱이 저장한 WAV의 길이
Duration wavDuration(Uint8List wav) => Duration(
  milliseconds: max(0, wav.length - _wavHeader) * 1000 ~/ (voiceSampleRate * 2),
);

/// 이 앱이 저장한 WAV의 소리 크기 0~1을 [bars]칸으로
List<double> wavLevels(Uint8List wav, int bars) =>
    _levels(_wavSamples(wav), bars);

/// 이 앱이 만든 WAV에서 가장 큰 소리 (0~32768). 기기가 재는 것과 같은 값이다.
int wavPeak(Uint8List wav) =>
    _wavSamples(wav).fold(0, (peak, s) => max(peak, s.abs()));

/// 이 앱이 만든 WAV의 가장 큰 소리가 [peak]가 되게 키우거나 줄인 사본.
/// 소리가 없으면(가장 큰 소리 0) 그대로 돌려준다.
Uint8List normalizeWav(Uint8List wav, int peak) {
  final now = wavPeak(wav);
  if (now == 0) return wav;
  final out = Uint8List.fromList(wav);
  final data = ByteData.sublistView(out, _wavHeader);
  for (var i = 0; i + 1 < data.lengthInBytes; i += 2) {
    final s = data.getInt16(i, Endian.little);
    data.setInt16(
      i,
      (s * peak / now).round().clamp(-32768, 32767),
      Endian.little,
    );
  }
  return out;
}

List<int> _wavSamples(Uint8List wav) {
  if (wav.length <= _wavHeader) return const [];
  final data = ByteData.sublistView(wav, _wavHeader);
  return [
    for (var i = 0; i + 1 < data.lengthInBytes; i += 2)
      data.getInt16(i, Endian.little),
  ];
}

List<double> _levels(List<int> samples, int bars) => [
  for (var b = 0; b < bars; b++)
    () {
      final from = samples.length * b ~/ bars;
      final to = samples.length * (b + 1) ~/ bars;
      var peak = 0;
      for (var i = from; i < to; i++) {
        peak = max(peak, samples[i].abs());
      }
      // 작은 말소리도 보이게 제곱근으로 키운다
      return sqrt(min(1, peak / 32768));
    }(),
];

/// 출력 한 칸이 덮는 입력을 평균해서 줄인다.
Int16List _resample(Int16List input, int from) {
  if (from == voiceSampleRate) return input;
  final out = Int16List(input.length * voiceSampleRate ~/ from);
  for (var i = 0; i < out.length; i++) {
    final start = i * from ~/ voiceSampleRate;
    final end = min(
      input.length,
      max(start + 1, (i + 1) * from ~/ voiceSampleRate),
    );
    var sum = 0;
    for (var j = start; j < end; j++) {
      sum += input[j];
    }
    out[i] = sum ~/ (end - start);
  }
  return out;
}
