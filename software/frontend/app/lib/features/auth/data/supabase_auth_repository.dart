import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/auth_repository.dart';

/// Supabase Auth 이메일 코드 로그인.
/// 처음 쓰는 주소면 같은 요청으로 가입된다 (서버 설정 `enable_signup`).
class SupabaseAuthRepository implements AuthRepository {
  const SupabaseAuthRepository(this._auth);

  final GoTrueClient _auth;

  static const _rateLimitCodes = {
    'over_email_send_rate_limit',
    'over_request_rate_limit',
  };

  @override
  bool get signedIn => _auth.currentSession != null;

  @override
  Stream<bool> get signedInChanges =>
      _auth.onAuthStateChange.map((s) => s.session != null);

  @override
  Future<void> requestCode(String email) async {
    try {
      await _auth.signInWithOtp(email: email, shouldCreateUser: true);
    } on AuthException catch (e) {
      throw _failure(e);
    }
  }

  @override
  Future<bool> verifyCode(String email, String code) async {
    try {
      final res = await _auth.verifyOTP(
        email: email,
        token: code,
        type: OtpType.email,
      );
      return res.session != null;
    } on AuthException catch (e) {
      // 틀린 코드와 만료된 코드를 서버가 같은 오류(otp_expired, 403)로 준다.
      if (e.code == 'otp_expired' || e.statusCode == '403') return false;
      throw _failure(e);
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();

  AuthFailure _failure(AuthException e) {
    if (e is AuthRetryableFetchException) {
      return const AuthFailure(AuthFailureKind.network);
    }
    if (_rateLimitCodes.contains(e.code) || e.statusCode == '429') {
      return const AuthFailure(AuthFailureKind.rateLimited);
    }
    return const AuthFailure(AuthFailureKind.unknown);
  }
}
