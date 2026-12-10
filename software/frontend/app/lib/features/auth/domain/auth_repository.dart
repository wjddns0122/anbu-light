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

/// 로그인 전 화면이라 실제 가구가 아닌 예시를 보인다.
const loginPreviewExample = LoginPreview(
  alias: '하계동 E',
  quietLabel: '2분',
  quietFraction: 0.06,
  lastSeenText: '1분 전에 기기 소식이 왔어요',
  recentMotion: [2, 2, 7, 17, 22, 11, 9],
);

/// 서버에 코드를 요청하거나 확인하지 못한 까닭. 화면은 이것으로 문구를 고른다.
enum AuthFailureKind {
  /// 요청 한도에 걸림. 같은 주소는 60초에 1번이고, 프로젝트 전체 메일 수도
  /// 시간당 한도가 있어(기본 메일 서비스는 2통) 언제 풀릴지 앱은 모른다.
  rateLimited,

  /// 인터넷이 없거나 서버에 닿지 못함
  network,

  /// 그 밖의 서버 오류
  unknown,
}

class AuthFailure implements Exception {
  const AuthFailure(this.kind);

  final AuthFailureKind kind;

  @override
  String toString() => 'AuthFailure(${kind.name})';
}

/// 이메일 6자리 코드 로그인 (F2)
abstract interface class AuthRepository {
  /// 이 기기에 로그인 세션이 남아 있는지 (앱을 다시 열 때 로그인 화면을 건너뛴다)
  bool get signedIn;

  /// 세션이 바뀔 때마다 로그인 여부. 토큰 갱신이 실패하는 등 서버 쪽에서 세션이 끝나면 false가 온다.
  Stream<bool> get signedInChanges;

  /// 실패하면 [AuthFailure]를 던진다.
  Future<void> requestCode(String email);

  /// 코드가 틀리거나 만료되면 false. 그 밖의 실패는 [AuthFailure]를 던진다.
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
