import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'features/auth/data/supabase_auth_repository.dart';
import 'features/auth/presentation/auth_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (SupabaseConfig.isSet) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
  } else if (kReleaseMode) {
    // 배포용 빌드가 가짜 로그인으로 나가지 않게 한다.
    throw StateError(
      'SUPABASE_URL·SUPABASE_PUBLISHABLE_KEY 없이 배포용으로 빌드했어요. '
      'README의 "Supabase 연결"을 보세요.',
    );
  }

  runApp(
    ProviderScope(
      overrides: [
        // 주소와 키가 없으면(개발용) 가짜 로그인을 쓴다.
        if (SupabaseConfig.isSet)
          authRepositoryProvider.overrideWithValue(
            SupabaseAuthRepository(Supabase.instance.client.auth),
          ),
      ],
      child: const AnbuGuardianApp(),
    ),
  );
}
