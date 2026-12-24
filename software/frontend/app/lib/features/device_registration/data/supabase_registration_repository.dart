import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

/// 기기 등록(F10)을 Supabase로 한다 (I3 6절 `register_device`, B9).
class SupabaseRegistrationRepository implements RegistrationRepository {
  const SupabaseRegistrationRepository(this._client);

  final SupabaseClient _client;

  static const _columns = 'household_id, alias, device_id, last_seen_at';

  @override
  Future<bool> hasHousehold() async {
    final rows = await _client
        .from('household_status')
        .select('household_id')
        .limit(1);
    return rows.isNotEmpty;
  }

  @override
  Future<void> updateName(String name) async {
    try {
      await _client.rpc<void>(
        'update_my_profile',
        params: {'p_display_name': name},
      );
    } on PostgrestException catch (e) {
      throw RegistrationException(
        e.message == 'invalid_input'
            ? '내 이름은 30자까지 쓸 수 있어요.'
            : '내 이름을 저장하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      );
    }
  }

  @override
  Future<String> register(DeviceClaim claim, String alias) async {
    try {
      return await _client.rpc<String>(
        'register_device',
        params: {
          'p_device_id': claim.deviceId,
          'p_claim_code': claim.code,
          'p_household_alias': alias,
        },
      );
    } on PostgrestException catch (e) {
      if (e.message == 'device_taken') {
        // 등록은 됐는데 응답을 못 받고 다시 눌렀을 수 있다. 내 가구만 보인다 (RLS).
        final mine = await _client
            .from('household_status')
            .select('household_id')
            .eq('device_id', claim.deviceId)
            .limit(1)
            .maybeSingle();
        if (mine != null) return mine['household_id'] as String;
      }
      throw RegistrationException(switch (e.message) {
        'device_taken' => '이미 다른 가구에 등록된 기기예요. 설치를 도와준 분께 알려 주세요.',
        'claim_failed' => '기기 번호나 등록 코드가 맞지 않아요. 기기 바닥의 라벨을 다시 확인해 주세요.',
        'not_guardian' => '보호자 계정만 기기를 등록할 수 있어요.',
        'invalid_input' => '가구 별칭을 30자 안으로 써 주세요.',
        // 함수가 서버에 없다 (앱이 서버보다 먼저 나간 경우)
        _ when e.code == 'PGRST202' => '아직 준비 중인 기능이에요.',
        _ => '등록하지 못했어요. 잠시 뒤 다시 시도해 주세요.',
      });
    }
  }

  @override
  Future<RegisteredHousehold?> fetchHousehold(String? householdId) async {
    // 홈과 같은 순서로 고른다
    final rows = await _client
        .from('household_status')
        .select(_columns)
        .order('status_rank', ascending: true)
        .order('alias', ascending: true);
    if (rows.isEmpty) return null;
    final r = rows.firstWhere(
      (x) => x['household_id'] == householdId,
      orElse: () => rows.first,
    );
    final seen = r['last_seen_at'] as String?;
    final assigned = await _client
        .from('device_assignments')
        .select('valid_from')
        .eq('household_id', r['household_id'] as String)
        .isFilter('valid_to', null)
        .order('valid_from', ascending: false)
        .limit(1)
        .maybeSingle();
    return RegisteredHousehold(
      householdId: r['household_id'] as String,
      alias: r['alias'] as String,
      deviceId: r['device_id'] as String?,
      lastSeenAt: seen == null ? null : DateTime.parse(seen),
      installedAt: assigned == null
          ? null
          : DateTime.parse(assigned['valid_from'] as String),
    );
  }
}
