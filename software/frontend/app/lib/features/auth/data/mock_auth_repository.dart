import '../domain/auth_repository.dart';

/// Supabase 주소와 키 없이 띄울 때 (개발용 빌드, 위젯 시험)
class MockAuthRepository implements AuthRepository {
  const MockAuthRepository();

  @override
  bool get signedIn => false;

  @override
  Stream<bool> get signedInChanges => const Stream.empty();

  @override
  Future<void> requestCode(String email) async {}

  /// mock: 6자리면 통과
  @override
  Future<bool> verifyCode(String email, String code) async => code.length == 6;

  @override
  Future<void> signOut() async {}
}
