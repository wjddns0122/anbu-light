import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/server_read.dart';
import '../../voice/domain/voice_repository.dart' show voiceTransferTimeout;
import '../domain/voice_push_models.dart';
import '../domain/voice_push_repository.dart';

/// 음성 바로 보내기(F12)를 Supabase로 보낸다 (F12 약속: 버킷 `voice-push`,
/// 함수 `send_voice_push`, 표 `voice_pushes`).
class SupabaseVoicePushRepository implements VoicePushRepository {
  const SupabaseVoicePushRepository(this._client);

  final SupabaseClient _client;

  static const _bucket = 'voice-push';
  static const _table = 'voice_pushes';
  static const _columns =
      'id, duration_ms, play_after, created_at, delivered_at, attempts, '
      'played_at, heard_at, failed_at, member:members(display_name)';

  static const _notReady = '아직 준비 중인 기능이에요.';
  static const _notGuardian = '이 가구의 보호자만 음성을 보낼 수 있어요.';

  @override
  Future<VoicePushSent> send({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
    DateTime? playAfter,
  }) async {
    var again = false;
    try {
      await _client.storage
          .from(_bucket)
          .uploadBinary(
            path,
            wav,
            fileOptions: const FileOptions(contentType: 'audio/wav'),
          )
          // 여기서 끊어야, 보내지 못했다고 알린 뒤에 늦게 올라간 음성을 이어서 보내지 않는다
          .timeout(voiceTransferTimeout);
    } on StorageException catch (e) {
      // 같은 파일이 이미 있으면, 올라갔는데 응답만 못 받은 것이다.
      again = e.statusCode == '409' || e.error == 'Duplicate';
      if (!again) throw VoicePushException(_uploadError(e));
    }
    // 앞서 보내기까지 됐으면 그 음성을 쓴다 (기기가 같은 음성을 두 번 틀지 않게).
    if (again) {
      if (await _sentId(path) case final id?) {
        return (id: id, already: true);
      }
    }
    try {
      final id = await _client
          .rpc<dynamic>(
            'send_voice_push',
            params: {
              'p_household_id': householdId,
              'p_storage_path': path,
              'p_duration_ms': duration.inMilliseconds,
              'p_play_after': playAfter?.toUtc().toIso8601String(),
            },
          )
          .timeout(serverTimeout);
      return (id: id as String, already: false);
    } on PostgrestException catch (e) {
      throw VoicePushException(switch (e.message) {
        'not_member' => _notGuardian,
        'invalid_input' => '음성을 보내지 못했어요. 다시 녹음해서 보내 주세요.',
        // 함수가 서버에 없다 (앱이 서버보다 먼저 나간 경우)
        _ when e.code == 'PGRST202' => _notReady,
        _ => '음성을 보내지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      });
    }
  }

  Future<String?> _sentId(String path) async {
    try {
      final row = await _client
          .from(_table)
          .select('id')
          .eq('storage_path', path)
          .maybeSingle()
          .timeout(serverTimeout);
      return row?['id'] as String?;
    } on PostgrestException {
      return null; // 찾지 못하면 보내기를 시도한다
    }
  }

  static String _uploadError(StorageException e) => switch (e.statusCode) {
    // 버킷이 서버에 없다 (앱이 서버보다 먼저 나간 경우)
    '404' => _notReady,
    '403' => _notGuardian,
    '413' => '음성이 너무 커요. 30초 안으로 다시 녹음해 주세요.',
    _ => '음성을 올리지 못했어요. 잠시 뒤 다시 시도해 주세요.',
  };

  @override
  Future<VoicePush> fetch(String id) async {
    final List<Map<String, dynamic>> rows;
    try {
      // maybeSingle()은 실패하면 오류 코드 자리에 HTTP 상태를 넣어 PGRST205를 알 수 없다. 목록으로 읽는다
      rows = await _client.from(_table).select(_columns).eq('id', id).limit(1);
    } on PostgrestException catch (e) {
      // 표가 서버에 없다
      if (e.code == 'PGRST205' || e.code == '42P01') {
        throw const VoicePushException(_notReady);
      }
      rethrow;
    }
    if (rows.isEmpty) throw const VoicePushException('보낸 음성을 찾지 못했어요.');
    return voicePushFromRow(rows.first);
  }
}

/// `voice_pushes` 행 하나를 화면 값으로
VoicePush voicePushFromRow(Map<String, dynamic> r) {
  DateTime? at(String key) => switch (r[key]) {
    final String s => DateTime.parse(s),
    _ => null,
  };
  final name = (r['member'] as Map<String, dynamic>?)?['display_name'];
  return VoicePush(
    id: r['id'] as String,
    createdAt: at('created_at')!,
    playAfter: at('play_after') ?? at('created_at')!,
    duration: Duration(milliseconds: (r['duration_ms'] as num).toInt()),
    deliveredAt: at('delivered_at'),
    playedAt: at('played_at'),
    heardAt: at('heard_at'),
    failedAt: at('failed_at'),
    attempts: (r['attempts'] as num?)?.toInt() ?? 0,
    by: name is String && name.trim().isNotEmpty ? name : null,
  );
}
