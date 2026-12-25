import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/server_read.dart';
import '../domain/voice_models.dart';
import '../domain/voice_repository.dart';

/// 가족 음성(F9)을 Supabase에 올리고 읽는다 (I3 8절, B8).
class SupabaseVoiceRepository implements VoiceRepository {
  const SupabaseVoiceRepository(this._client);

  final SupabaseClient _client;

  static const _bucket = 'voice';

  /// 화면에 보일 바꾼 기록 수
  static const _history = 10;

  @override
  Future<List<VoiceMessage>> fetchMessages(String householdId) async {
    final rows = await _client
        .from('voice_messages')
        .select(
          'storage_path, duration_ms, created_at, '
          'member:members(display_name)',
        )
        .eq('household_id', householdId)
        // 번호가 가장 큰 것이 지금 목소리다
        .order('version', ascending: false)
        .limit(_history);
    return [
      for (final r in rows)
        VoiceMessage(
          path: r['storage_path'] as String,
          createdAt: DateTime.parse(r['created_at'] as String),
          duration: switch (r['duration_ms']) {
            final int ms => Duration(milliseconds: ms),
            _ => null,
          },
          by:
              (r['member'] as Map<String, dynamic>?)?['display_name']
                  as String?,
        ),
    ];
  }

  @override
  Future<Uint8List> download(String path) =>
      _client.storage.from(_bucket).download(path);

  @override
  Future<void> save({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
  }) async {
    try {
      await _client.storage
          .from(_bucket)
          .uploadBinary(
            path,
            wav,
            fileOptions: const FileOptions(contentType: 'audio/wav'),
          )
          // 여기서 끊어야, 늦게 올라간 옛 목소리가 새 목소리를 덮지 않는다
          .timeout(voiceTransferTimeout);
    } on StorageException catch (e) {
      // 같은 파일이 이미 있으면, 올라갔는데 응답만 못 받은 것이다. 이어서 남긴다.
      final uploaded = e.statusCode == '409' || e.error == 'Duplicate';
      if (!uploaded) {
        throw const VoiceException('목소리를 올리지 못했어요. 잠시 뒤 다시 시도해 주세요.');
      }
    }
    try {
      await _client
          .rpc<void>(
            'add_voice_message',
            params: {
              'p_household_id': householdId,
              'p_storage_path': path,
              'p_duration_ms': duration.inMilliseconds,
            },
          )
          .timeout(serverTimeout);
    } on PostgrestException catch (e) {
      throw VoiceException(switch (e.message) {
        'not_guardian' => '이 가구의 보호자만 목소리를 바꿀 수 있어요.',
        // 함수가 서버에 없다 (앱이 서버보다 먼저 나간 경우)
        _ when e.code == 'PGRST202' => '아직 준비 중인 기능이에요.',
        _ => '목소리를 저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      });
    }
  }
}
