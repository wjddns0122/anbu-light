import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/home_providers.dart';
import '../data/mock_voice_repository.dart';
import '../domain/voice_models.dart';
import '../domain/voice_repository.dart';

final voiceRepositoryProvider =
    Provider<VoiceRepository>((ref) => const MockVoiceRepository());

final familyVoiceProvider = FutureProvider<FamilyVoice>((ref) {
  final id = ref.watch(selectedHouseholdProvider);
  return ref.watch(voiceRepositoryProvider).fetchVoice(id);
});

final recordingGuideProvider = Provider<RecordingGuide>(
  (ref) => ref.watch(voiceRepositoryProvider).recordingGuide(),
);
