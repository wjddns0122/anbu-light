/// 저장한 목소리 하나 (I3 8절 `voice_messages`)
class VoiceMessage {
  const VoiceMessage({
    required this.path,
    required this.createdAt,
    this.duration,
    this.by,
  });

  /// `voice` 버킷 안의 경로
  final String path;
  final DateTime createdAt;
  final Duration? duration;

  /// 녹음한 보호자의 이름 (별칭)
  final String? by;
}

/// C4 가족 음성. [messages]는 최근 것부터이고 첫 번째가 지금 목소리다.
class FamilyVoice {
  const FamilyVoice({required this.alias, required this.messages});

  final String alias;
  final List<VoiceMessage> messages;
}
