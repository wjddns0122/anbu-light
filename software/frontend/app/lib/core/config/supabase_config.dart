/// Supabase 주소와 publishable 키. 빌드할 때 넣는다 (README "Supabase 연결").
///
/// `flutter run --dart-define-from-file=config/supabase.json`
///
/// publishable 키는 앱에 들어가도 되는 키다 (읽을 수 있는 범위는 서버의 RLS가 정한다).
/// secret 키(옛 `service_role`)는 절대 넣지 않는다.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool get isSet => url.isNotEmpty && publishableKey.isNotEmpty;
}
