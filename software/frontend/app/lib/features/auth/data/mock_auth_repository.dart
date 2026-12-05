import '../domain/auth_repository.dart';

class MockAuthRepository implements AuthRepository {
  const MockAuthRepository();

  @override
  LoginPreview preview() => const LoginPreview(
    alias: '하계동 E',
    quietLabel: '2분',
    quietFraction: 0.06,
    lastSeenText: '1분 전에 기기 소식이 왔어요',
    recentMotion: [2, 2, 7, 17, 22, 11, 9],
  );

  @override
  Future<void> requestCode(String email) async {}

  /// mock: 6자리면 통과
  @override
  Future<bool> verifyCode(String email, String code) async => code.length == 6;

  @override
  Future<void> signOut() async {}

  @override
  String maskEmail(String email) {
    final at = email.indexOf('@');
    if (at <= 0) return 'b•••@example.com';
    return '${email[0]}•••${email.substring(at)}';
  }
}
