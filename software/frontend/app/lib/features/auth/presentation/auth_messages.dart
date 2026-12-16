import '../domain/auth_repository.dart';

/// 로그인 요청이 실패했을 때 보일 문구
String authFailureMessage(AuthFailureKind kind) => switch (kind) {
  AuthFailureKind.rateLimited => '코드 요청이 많아 잠시 막혔어요. 잠시 뒤에 다시 받아 주세요.',
  AuthFailureKind.network => '인터넷 연결을 확인하고 다시 시도해 주세요.',
  AuthFailureKind.unknown => '지금은 로그인할 수 없어요. 잠시 뒤에 다시 시도해 주세요.',
};
