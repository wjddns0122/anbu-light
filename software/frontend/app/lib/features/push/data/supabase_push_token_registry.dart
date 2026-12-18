import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/push_service.dart';

/// B6 토큰 함수. 같은 토큰은 서버에서 한 행이라 앱을 열 때마다 불러도 된다.
class SupabasePushTokenRegistry implements PushTokenRegistry {
  const SupabasePushTokenRegistry(this._client);

  final SupabaseClient _client;

  @override
  Future<void> register(String token) =>
      _client.rpc<void>('register_push_token', params: {'p_token': token});

  @override
  Future<void> unregister(String token) =>
      _client.rpc<void>('unregister_push_token', params: {'p_token': token});
}
