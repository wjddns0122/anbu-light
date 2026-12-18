import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../push/presentation/push_providers.dart';
import '../data/mock_auth_repository.dart';
import '../domain/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => const MockAuthRepository(),
);

/// A1에서 입력한 이메일 (A2에서 가린 형태로 보여 준다)
class LoginEmail extends Notifier<String> {
  @override
  String build() => '';

  void set(String email) => state = email;
}

final loginEmailProvider = NotifierProvider<LoginEmail, String>(LoginEmail.new);

/// 로그인했는지. 라우터가 이 값으로 로그인 전 화면만 열어 준다.
/// 보호자별 상태(보고 있는 가구, 설정 등)는 이 값을 watch해서 로그아웃하면 처음 값으로 돌아간다.
class AuthSession extends Notifier<bool> {
  @override
  bool build() {
    final repo = ref.watch(authRepositoryProvider);
    // 토큰 갱신 실패 등으로 서버 쪽 세션이 끝나면 로그인 화면으로 돌려보낸다.
    final sub = repo.signedInChanges.listen((signedIn) {
      if (!signedIn) state = false;
    }, onError: (Object _) {});
    ref.onDispose(sub.cancel);
    return repo.signedIn;
  }

  void signIn() => state = true;

  /// 서버 로그아웃이 실패해도 이 기기에서는 로그아웃한다.
  /// 푸시 토큰은 로그아웃하기 전에 해제한다 (로그아웃한 폰으로 알림이 가지 않게).
  Future<void> signOut() async {
    await ref.read(pushTokenSyncProvider).unregister();
    try {
      await ref.read(authRepositoryProvider).signOut();
    } finally {
      ref.invalidate(loginEmailProvider);
      state = false;
    }
  }
}

final authSessionProvider = NotifierProvider<AuthSession, bool>(
  AuthSession.new,
);
