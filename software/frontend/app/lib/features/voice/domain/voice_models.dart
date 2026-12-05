class VoiceSchedule {
  const VoiceSchedule(this.title, this.detail);
  final String title;
  final String detail;
}

class VoiceHistoryEntry {
  const VoiceHistoryEntry({
    required this.at,
    required this.description,
    required this.by,
  });

  final String at;
  final String description;
  final String by;
}

/// C4 가족 음성
class FamilyVoice {
  const FamilyVoice({
    required this.recordedNote,
    required this.savedOnDevice,
    required this.duration,
    required this.waveform,
    required this.playedBars,
    required this.phrase,
    required this.schedule,
    required this.history,
  });

  final String recordedNote;
  final bool savedOnDevice;
  final String duration;

  /// 막대 높이 0~1
  final List<double> waveform;
  final int playedBars;
  final String phrase;
  final List<VoiceSchedule> schedule;
  final List<VoiceHistoryEntry> history;
}

/// A7 녹음 화면 고정 값
class RecordingGuide {
  const RecordingGuide({
    required this.phrase,
    required this.tip,
    required this.limitSeconds,
    required this.format,
  });

  final String phrase;
  final String tip;
  final int limitSeconds;
  final String format;
}
