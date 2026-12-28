// 위젯 시험이 같이 쓰는 도구. 앱 전체를 360×800 화면에 띄운다.
import 'package:anbu_guardian/app.dart';
import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/widgets/app_notice.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// 앱 전체를 띄우고 라우터를 돌려준다.
Future<GoRouter> pumpApp(
  WidgetTester tester,
  ProviderContainer container, {
  bool signedIn = false,
  String? location,
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(container.dispose);
  if (signedIn) container.read(authSessionProvider.notifier).signIn();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const AnbuGuardianApp(),
    ),
  );
  await tester.pumpAndSettle();
  final router = container.read(appRouterProvider);
  if (location != null) {
    router.go(location);
    await tester.pumpAndSettle();
  }
  return router;
}

/// 앱을 띄운 뒤 다른 화면으로 간다.
Future<void> goTo(
  WidgetTester tester,
  ProviderContainer container,
  String path,
) async {
  container.read(appRouterProvider).go(path);
  await tester.pumpAndSettle();
}

/// 화면에 보이게 스크롤한 뒤 누른다.
Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// 화면 위쪽 안내(AppNotice)를 바로 닫는다. 안내는 아래쪽 버튼을 가리지 않으므로
/// 보통은 필요 없다. 위쪽(뒤로 가기 막대 등)을 누르는 시험만 사용자가 기다린 것처럼 먼저 닫는다.
Future<void> closeMessage(WidgetTester tester) async {
  AppNotice.hide();
  await tester.pumpAndSettle();
}

/// go로 바꾼 지금 경로 (push로 쌓은 화면은 반영되지 않는다)
String locationOf(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.toString();
