// 로그인(F2): 서버 오류 문구, 세션 이어 가기, 서버 쪽 세션 끝남
import 'dart:async';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/auth/domain/auth_repository.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    this.signedIn = false,
    this.requestFailure,
    this.verifyFailure,
    this.acceptCode = '123456',
  });

  @override
  final bool signedIn;
  final AuthFailure? requestFailure;
  final AuthFailure? verifyFailure;
  final String acceptCode;
  final changes = StreamController<bool>.broadcast();

  @override
  Stream<bool> get signedInChanges => changes.stream;

  @override
  Future<void> requestCode(String email) async {
    if (requestFailure != null) throw requestFailure!;
  }

  @override
  Future<bool> verifyCode(String email, String code) async {
    if (verifyFailure != null) throw verifyFailure!;
    return code == acceptCode;
  }

  @override
  Future<void> signOut() async {}
}

ProviderContainer containerWith(FakeAuthRepository repo) => ProviderContainer(
  overrides: [authRepositoryProvider.overrideWithValue(repo)],
);

Future<void> enterEmail(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), 'guardian@example.com');
  await tester.pump();
  await tap(tester, find.text('코드 받기'));
}

Future<void> enterCode(WidgetTester tester, String code) async {
  for (final d in code.split('')) {
    await tester.tap(find.text(d).last);
    await tester.pump();
  }
  await tap(tester, find.text('확인'));
}

void main() {
  testWidgets('코드 요청 한도에 걸리면 알려 주고 이메일 화면에 남는다', (tester) async {
    final repo = FakeAuthRepository(
      requestFailure: const AuthFailure(AuthFailureKind.rateLimited),
    );
    final router = await pumpApp(tester, containerWith(repo));

    await enterEmail(tester);
    expect(find.textContaining('요청이 많아'), findsOneWidget);
    expect(locationOf(router), Routes.login);
    expect(find.text('메일로 받은 코드\n6자리를 입력하세요'), findsNothing);
  });

  testWidgets('틀린 코드는 다시 입력하게 하고, 맞는 코드면 로그인한다', (tester) async {
    final repo = FakeAuthRepository();
    final container = containerWith(repo);
    await pumpApp(tester, container);
    await enterEmail(tester);

    await enterCode(tester, '000000');
    expect(find.textContaining('코드가 맞지 않거나'), findsOneWidget);
    expect(container.read(authSessionProvider), isFalse);

    await enterCode(tester, '123456');
    expect(container.read(authSessionProvider), isTrue);
  });

  testWidgets('코드 확인 중 인터넷이 끊기면 알려 주고 로그인하지 않는다', (tester) async {
    final repo = FakeAuthRepository(
      verifyFailure: const AuthFailure(AuthFailureKind.network),
    );
    final container = containerWith(repo);
    await pumpApp(tester, container);
    await enterEmail(tester);

    await enterCode(tester, '123456');
    expect(find.textContaining('인터넷 연결'), findsOneWidget);
    expect(container.read(authSessionProvider), isFalse);
  });

  testWidgets('세션이 남아 있으면 앱을 열 때 로그인 없이 홈으로 간다', (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    final router = await pumpApp(tester, containerWith(repo));
    expect(locationOf(router), Routes.home);
  });

  testWidgets('세션이 없으면 앱을 열 때 로그인 화면으로 간다', (tester) async {
    final router = await pumpApp(tester, containerWith(FakeAuthRepository()));
    expect(locationOf(router), Routes.login);
  });

  testWidgets('세션이 남아 있으면 경로 없이 열어도 홈으로 간다', (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    final router = await pumpApp(tester, containerWith(repo), location: '/');
    expect(locationOf(router), Routes.home);
  });

  testWidgets('서버 쪽에서 세션이 끝나면 로그인 화면으로 돌아간다', (tester) async {
    final repo = FakeAuthRepository(signedIn: true);
    final container = containerWith(repo);
    final router = await pumpApp(tester, container, location: Routes.home);
    expect(locationOf(router), Routes.home);

    repo.changes.add(false);
    await tester.pumpAndSettle();
    expect(container.read(authSessionProvider), isFalse);
    expect(locationOf(router), Routes.login);
  });
}
