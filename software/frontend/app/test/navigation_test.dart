// 화면 이동·로그인 상태를 실제 라우터와 화면으로 확인한다.
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_list_screen.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/auth/presentation/login_code_screen.dart';
import 'package:anbu_guardian/features/auth/presentation/login_email_screen.dart';
import 'package:anbu_guardian/features/auth/presentation/widgets/code_input.dart';
import 'package:anbu_guardian/features/device_registration/presentation/qr_scan_screen.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/onboarding/presentation/notification_permission_screen.dart';
import 'package:anbu_guardian/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> _enterCode(WidgetTester tester) async {
  for (final d in ['1', '2', '3', '4', '5', '6']) {
    await tap(
      tester,
      find.descendant(of: find.byType(NumberKeypad), matching: find.text(d)),
    );
  }
}

void main() {
  testWidgets('F2 A1 → A2 → A3 → A4, 뒤로 가기가 앞 단계로 간다', (tester) async {
    await pumpApp(tester, ProviderContainer());
    // push로 쌓은 화면은 경로 대신 지금 보이는 화면으로 확인한다.
    void expectScreen(Type t) => expect(find.byType(t), findsOneWidget);

    // 메일 주소 꼴이 아니면 "코드 받기"가 꺼져 있다
    await tap(tester, find.text('코드 받기'));
    expectScreen(LoginEmailScreen);

    await tester.enterText(find.byType(TextField), 'guardian@example.com');
    await tester.pumpAndSettle();
    await tap(tester, find.text('코드 받기'));
    expectScreen(LoginCodeScreen);
    expect(find.text('g•••@example.com 으로 보냈어요'), findsOneWidget);

    await _enterCode(tester);
    await tap(tester, find.text('확인'));
    expectScreen(NotificationPermissionScreen);

    await tap(tester, find.text('알림 허용하고 계속'));
    expectScreen(QrScanScreen);

    await tap(tester, find.byTooltip('뒤로'));
    expectScreen(NotificationPermissionScreen);
    await tap(tester, find.byTooltip('뒤로'));
    expectScreen(LoginCodeScreen);

    // 돌아오면 코드 칸이 비어 있어서 같은 코드로 A3가 또 쌓이지 않는다
    final confirm = tester.widget<InkWell>(
      find.ancestor(of: find.text('확인'), matching: find.byType(InkWell)),
    );
    expect(confirm.onTap, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('앞 화면 없이 연 화면에서 뒤로 가기는 홈으로 간다', (tester) async {
    final router = await pumpApp(
      tester,
      ProviderContainer(),
      signedIn: true,
      location: Routes.notifications,
    );
    await tap(tester, find.byTooltip('뒤로').first);
    expect(locationOf(router), Routes.home);
  });

  testWidgets('B8에서 시스템 뒤로 가기는 알림 목록으로 간다', (tester) async {
    final router = await pumpApp(
      tester,
      ProviderContainer(),
      signedIn: true,
      location: Routes.alertClosed(MockAlertRepository.noResponseId),
    );
    expect(find.text('알림을 닫았어요'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(locationOf(router), Routes.alerts);
    expect(find.byType(AlertListScreen), findsOneWidget);
  });

  testWidgets('B8 "홈으로" 뒤에 알림 탭을 누르면 B8이 아니라 목록이 나온다', (tester) async {
    final router = await pumpApp(
      tester,
      ProviderContainer(),
      signedIn: true,
      location: Routes.alertClosed(MockAlertRepository.noResponseId),
    );
    await tap(tester, find.text('홈으로'));
    expect(locationOf(router), Routes.home);

    await tap(tester, find.text('알림').last);
    expect(locationOf(router), Routes.alerts);
    expect(find.byType(AlertListScreen), findsOneWidget);
  });

  testWidgets('설정 > 와이파이 다시 설정은 등록 단계 없이 설정으로 돌아온다', (tester) async {
    final router = await pumpApp(
      tester,
      ProviderContainer(),
      signedIn: true,
      location: Routes.settings,
    );
    await tap(tester, find.text('기기 와이파이 다시 설정'));
    expect(locationOf(router), Routes.settingsWifi);
    expect(find.text('와이파이 다시 설정'), findsOneWidget);
    expect(find.text('기기 등록'), findsNothing);

    await tap(tester, find.text('와이파이 설정 열기'));
    expect(locationOf(router), Routes.settings);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('로그아웃하면 로그인 화면으로 가고, 보호자별 상태가 처음으로 돌아간다', (tester) async {
    final container = ProviderContainer();
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.settings,
    );
    container
        .read(selectedHouseholdProvider.notifier)
        .select(MockHomeRepository.offlineId);

    await tap(tester, find.text('로그아웃'));
    expect(container.read(authSessionProvider), isFalse);
    expect(locationOf(router), Routes.login);
    expect(
      container.read(selectedHouseholdProvider),
      MockHomeRepository.normalId,
    );

    // 로그인 뒤 화면은 열 수 없다
    for (final path in [
      Routes.home,
      Routes.alertDetail(MockAlertRepository.noResponseId),
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.login);
    }
  });

  testWidgets('홈이 알림 상태면 알림 상세로 갈 수 있다 (F3)', (tester) async {
    final container = ProviderContainer();
    final router = await pumpApp(tester, container, signedIn: true);
    container
        .read(selectedHouseholdProvider.notifier)
        .select(MockHomeRepository.alertId);
    router.go(Routes.home);
    await tester.pumpAndSettle();

    await tap(tester, find.text('알림 열고 처리하기'));
    expect(
      locationOf(router),
      Routes.alertDetail(MockAlertRepository.noResponseId),
    );
  });

  testWidgets('경로 없이 열면 로그인 전에는 로그인, 뒤에는 홈으로 간다', (tester) async {
    final container = ProviderContainer();
    final router = await pumpApp(tester, container, location: '/');
    expect(locationOf(router), Routes.login);

    container.read(authSessionProvider.notifier).signIn();
    router.go('/');
    await tester.pumpAndSettle();
    expect(locationOf(router), Routes.home);
  });
}
