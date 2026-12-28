import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/domain/auth_repository.dart';
import '../domain/settings_models.dart';
import '../domain/settings_repository.dart';

/// 내 정보를 Supabase에서 읽고 고친다 (I3 6절 `update_my_profile`·`update_my_phone`).
class SupabaseSettingsRepository implements SettingsRepository {
  SupabaseSettingsRepository(this._client, {User? Function()? currentUser})
    : _user = currentUser ?? (() => _client.auth.currentUser);

  final SupabaseClient _client;
  final User? Function() _user;

  @override
  Future<MyProfile> fetchProfile() async {
    final user = _user();
    if (user == null) throw const SettingsException('다시 로그인해 주세요.');
    final row = await _client
        .from('members')
        .select('display_name, member_phones(phone)')
        .eq('id', user.id)
        .maybeSingle();
    // 한 사람에 한 행이라 객체로 온다. 목록으로 와도 읽는다.
    final phones = row?['member_phones'];
    final phone = phones is List ? phones.firstOrNull : phones;
    return MyProfile(
      name: (row?['display_name'] as String?)?.trim() ?? '',
      maskedEmail: maskEmail(user.email ?? ''),
      phone: (phone as Map<String, dynamic>?)?['phone'] as String?,
    );
  }

  @override
  Future<Map<String, String>> fetchHouseholdAliases() async {
    final rows = await _client
        .from('household_status')
        .select('household_id, alias')
        .order('alias', ascending: true);
    return {
      for (final r in rows) r['household_id'] as String: r['alias'] as String,
    };
  }

  @override
  Future<int> countGuardians(String householdId) async {
    final rows = await _client
        .from('household_members')
        .select('member:members(role)')
        .eq('household_id', householdId);
    return rows
        .where(
          (r) => (r['member'] as Map<String, dynamic>?)?['role'] == 'guardian',
        )
        .length;
  }

  @override
  Future<void> updateName(String name) =>
      _call('update_my_profile', {'p_display_name': name});

  @override
  Future<void> updatePhone(String? phone) =>
      _call('update_my_phone', {'p_phone': phone});

  Future<void> _call(String fn, Map<String, Object?> params) async {
    try {
      await _client.rpc<void>(fn, params: params);
    } on PostgrestException catch (e) {
      throw SettingsException(switch (e.message) {
        _ when e.code == 'PGRST202' => '아직 준비 중인 기능이에요.',
        'invalid_input' =>
          fn == 'update_my_phone' ? '전화번호를 확인해 주세요.' : '이름은 30자까지 쓸 수 있어요.',
        'not_guardian' => '보호자만 연락처를 넣을 수 있어요.',
        'not_member' => '다시 로그인해 주세요.',
        _ => '저장하지 못했어요. 잠시 뒤 다시 해 주세요.',
      });
    }
  }
}
