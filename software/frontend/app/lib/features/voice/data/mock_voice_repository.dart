import '../domain/voice_models.dart';
import '../domain/voice_repository.dart';

class MockVoiceRepository implements VoiceRepository {
  const MockVoiceRepository();

  static const _phrase = '"어머니, 괜찮으시면 버튼 눌러 주세요."';

  @override
  Future<FamilyVoice> fetchVoice(String? householdId) async => const FamilyVoice(
        recordedNote: '12.05 녹음 · 바꾸면 1시간 안에 반영',
        savedOnDevice: true,
        duration: '0:06',
        waveform: [
          .17, .28, .44, .67, .39, .78, .89, .56, .33, .83, .94, .61, .39,
          .78, 1, .67, .39, .28, .56, .78, .83, .56, .33, .22, .17, .17,
        ],
        playedBars: 9,
        phrase: _phrase,
        schedule: [
          VoiceSchedule('8시간 움직임이 없을 때', '5분 간격으로 최대 3번'),
          VoiceSchedule('어르신이 버튼을 누르면', '"고마워요" 안내 후 정상으로'),
        ],
        history: [
          VoiceHistoryEntry(at: '12.05 14:20', description: '지금 목소리', by: '보호자5'),
          VoiceHistoryEntry(
            at: '12.05 14:12',
            description: '다시 녹음함 (잡음)',
            by: '보호자5',
          ),
        ],
      );

  @override
  RecordingGuide recordingGuide() => const RecordingGuide(
        phrase: '"어머니, 괜찮으시면\n버튼 눌러 주세요."',
        tip: '평소 부르는 호칭으로 바꿔도 돼요',
        limitSeconds: 20,
        format: '16kHz 모노',
      );
}
