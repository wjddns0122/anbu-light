/// 로그인 미리보기 카드 (A1)에 보여 줄 예시 가구
class LoginPreview {
  const LoginPreview({
    required this.alias,
    required this.quietLabel,
    required this.quietFraction,
    required this.lastSeenText,
    required this.recentMotion,
  });

  final String alias;
  final String quietLabel;
  final double quietFraction;
  final String lastSeenText;
  final List<double> recentMotion;
}

/// 이메일 6자리 코드 로그인 (F2). 지금은 mock이다.
abstract interface class AuthRepository {
  LoginPreview preview();

  Future<void> requestCode(String email);

  Future<bool> verifyCode(String email, String code);

  Future<void> signOut();
}

/// 코드가 간 메일 주소를 가린 형태. "guardian@example.com" → "g•••@example.com".
/// 주소 꼴이 아니면 빈 문자열.
String maskEmail(String email) {
  final at = email.indexOf('@');
  if (at <= 0) return '';
  return '${email[0]}•••${email.substring(at)}';
}
