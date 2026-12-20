import 'voice_models.dart';

abstract interface class VoiceRepository {
  Future<FamilyVoice> fetchVoice(String? householdId);

  RecordingGuide recordingGuide();
}
