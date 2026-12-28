// Supabase Auth 응답을 앱의 로그인 결과로 바꾸는지 (실제 gotrue 라이브러리, 가짜 HTTP)
import 'dart:async';
import 'dart:convert';

import 'package:anbu_guardian/features/auth/data/supabase_auth_repository.dart';
import 'package:anbu_guardian/features/auth/domain/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _email = 'guardian@example.com';

/// 지금 Supabase Auth의 오류 응답 모양 (API 버전 2024-01-01)
http.Response _error(int status, String code) => http.Response(
  jsonEncode({'code': code, 'message': code}),
  status,
  headers: {
    'content-type': 'application/json',
    'x-supabase-api-version': '2024-01-01',
  },
);

GoTrueClient _client(Future<http.Response> Function() respond) => GoTrueClient(
  url: 'https://example.supabase.co/auth/v1',
  httpClient: MockClient((_) => respond()),
  flowType: AuthFlowType.implicit,
  autoRefreshToken: false,
);

SupabaseAuthRepository _repo(Future<http.Response> Function() respond) =>
    SupabaseAuthRepository(_client(respond));

/// 서명 없는 시험용 세션 (1시간 뒤 만료)
String _sessionJson() {
  String part(Map<String, Object> m) =>
      base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(hours: 1));
  final expSec = exp.millisecondsSinceEpoch ~/ 1000;
  return jsonEncode({
    'access_token':
        '${part({'alg': 'none'})}.${part({'sub': 'u1', 'exp': expSec})}.x',
    'refresh_token': 'r1',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expSec,
    'user': {
      'id': 'u1',
      'aud': 'authenticated',
      'app_metadata': <String, Object>{},
      'user_metadata': <String, Object>{},
      'created_at': '2026-12-10T00:00:00Z',
    },
  });
}

Future<AuthFailureKind?> _requestFailure(SupabaseAuthRepository repo) async {
  try {
    await repo.requestCode(_email);
    return null;
  } on AuthFailure catch (e) {
    return e.kind;
  }
}

Future<Object> _verify(SupabaseAuthRepository repo) async {
  try {
    return await repo.verifyCode(_email, '123456');
  } on AuthFailure catch (e) {
    return e.kind;
  }
}

void main() {
  test('서버가 대답하지 않으면 기다리다 인터넷 문제로 알린다', () async {
    final repo = SupabaseAuthRepository(
      _client(() => Completer<http.Response>().future),
      timeout: const Duration(milliseconds: 20),
    );
    expect(await _requestFailure(repo), AuthFailureKind.network);
    expect(await _verify(repo), AuthFailureKind.network);
  });

  test('코드 요청이 성공하면 아무것도 던지지 않는다', () async {
    final repo = _repo(() async => http.Response('{}', 200));
    expect(await _requestFailure(repo), isNull);
  });

  test('코드 요청 제한(429)은 rateLimited', () async {
    final repo = _repo(() async => _error(429, 'over_email_send_rate_limit'));
    expect(await _requestFailure(repo), AuthFailureKind.rateLimited);
  });

  test('서버에 닿지 못하면 network', () async {
    final repo = _repo(() async => throw http.ClientException('no network'));
    expect(await _requestFailure(repo), AuthFailureKind.network);
  });

  test('서버 오류(5xx)는 인터넷 문제가 아니라 unknown', () async {
    final repo = _repo(() async => http.Response('oops', 503));
    expect(await _requestFailure(repo), AuthFailureKind.unknown);
  });

  test('틀리거나 만료된 코드(otp_expired, 403)는 false', () async {
    final repo = _repo(() async => _error(403, 'otp_expired'));
    expect(await _verify(repo), isFalse);
  });

  test('코드 확인 중 서버에 닿지 못하면 network', () async {
    final repo = _repo(() async => throw http.ClientException('no network'));
    expect(await _verify(repo), AuthFailureKind.network);
  });

  test('로그아웃은 서버에 닿지 못해도 오류 없이 이 기기에서 로그아웃한다', () async {
    final client = _client(
      () async => throw http.ClientException('no network'),
    );
    await client.setInitialSession(_sessionJson());
    final repo = SupabaseAuthRepository(client);
    expect(repo.signedIn, isTrue);

    await expectLater(repo.signOut(), completes);
    expect(repo.signedIn, isFalse);
  });
}
