// 셀프 리뷰(PR #26)에서 고친 화면 이동·알림 닫기·로그인 상태를
// 실제 라우터와 화면으로 돌려 확인한다.
import 'package:anbu_guardian/app.dart';
import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/widgets/charts/app_bar_chart.dart';
import 'package:anbu_guardian/core/widgets/charts/app_line_chart.dart';
import 'package:anbu_guardian/core/widgets/emergency_banner.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_list_screen.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/auth/presentation/login_code_screen.dart';
import 'package:anbu_guardian/features/auth/presentation/login_email_screen.dart';
import 'package:anbu_guardian/features/auth/presentation/widgets/code_input.dart';
import 'package:anbu_guardian/features/device_registration/presentation/qr_scan_screen.dart';
import 'package:anbu_guardian/features/onboarding/presentation/notification_permission_screen.dart';
import 'package:anbu_guardian/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// close가 불렸는지 기록하는 mock
class _RecordingAlertRepository extends MockAlertRepository {
  final closed = <(String, CloseReason)>[];

  @override
  Future<void> close(String alertId, CloseReason reason) async {
    closed.add((alertId, reason));
  }
}

/// 360×800 화면에 앱 전체를 띄운다.
Future<GoRouter> _pumpApp(
  WidgetTester tester,
  ProviderContainer container, {
  bool signedIn = false,
}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(container.dispose);
  if (signedIn) container.read(authSessionProvider.notifier).signIn();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const AnbuGuardianApp(),
    ),
  );
  await tester.pumpAndSettle();
  return container.read(appRouterProvider);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _location(GoRouter router) =>
    router.routerDelegate.currentConfiguration.uri.toString();

void main() {
  testWidgets('A1 → A2 → A3 → A4, 뒤로 가기가 앞 단계로 간다', (tester) async {
    await _pumpApp(tester, ProviderContainer());
    // push로 쌓은 화면은 경로 대신 지금 보이는 화면으로 확인한다.
    void expectScreen(Type t) => expect(find.byType(t), findsOneWidget);

    // 메일 주소 꼴이 아니면 "코드 받기"가 꺼져 있다
    await _tap(tester, find.text('코드 받기'));
    expectScreen(LoginEmailScreen);

    await tester.enterText(find.byType(TextField), 'guardian@example.com');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('코드 받기'));
    expectScreen(LoginCodeScreen);

    for (final d in ['1', '2', '3', '4', '5', '6']) {
      await _tap(
        tester,
        find.descendant(of: find.byType(NumberKeypad), matching: find.text(d)),
      );
    }
    await _tap(tester, find.text('확인'));
    expectScreen(NotificationPermissionScreen);

    await _tap(tester, find.text('알림 허용하고 계속'));
    expectScreen(QrScanScreen);

    await _tap(tester, find.byTooltip('뒤로'));
    expectScreen(NotificationPermissionScreen);
    await _tap(tester, find.byTooltip('뒤로'));
    expectScreen(LoginCodeScreen);
    expect(tester.takeException(), isNull);
  });

  testWidgets('앞 화면 없이 연 화면에서 뒤로 가기는 홈으로 간다', (tester) async {
    final router = await _pumpApp(tester, ProviderContainer(), signedIn: true);
    router.go(Routes.notifications);
    await tester.pumpAndSettle();

    await _tap(tester, find.byTooltip('뒤로').first);
    expect(_location(router), Routes.home);
    expect(tester.takeException(), isNull);
  });

  testWidgets('탭 없는 화면의 119 띠가 시스템 내비게이션 바에 가리지 않는다', (tester) async {
    const navBar = 48.0;
    tester.view.padding = const FakeViewPadding(bottom: navBar);
    tester.view.viewPadding = const FakeViewPadding(bottom: navBar);
    await _pumpApp(tester, ProviderContainer());
    expect(find.byType(LoginEmailScreen), findsOneWidget);

    final banner = find.byType(EmergencyBanner);
    await tester.ensureVisible(banner);
    await tester.pumpAndSettle();
    expect(tester.getRect(banner).bottom, lessThanOrEqualTo(800 - navBar));
  });

  testWidgets('C1 "답 고르기"가 알림을 닫고 B8로 간다', (tester) async {
    final repo = _RecordingAlertRepository();
    final container = ProviderContainer(
      overrides: [alertRepositoryProvider.overrideWithValue(repo)],
    );
    final router = await _pumpApp(tester, container, signedIn: true);
    router.go(Routes.alerts);
    await tester.pumpAndSettle();

    await _tap(tester, find.text('답 고르기'));
    await _tap(tester, find.text('외출 중이었어요'));
    await _tap(tester, find.text('이 답으로 알림 닫기'));

    expect(repo.closed, [
      (MockAlertRepository.noResponseId, CloseReason.outing),
    ]);
    expect(
      _location(router),
      Routes.alertClosed(MockAlertRepository.noResponseId),
    );
  });

  testWidgets('B8에서 시스템 뒤로 가기는 알림 목록으로 간다', (tester) async {
    final router = await _pumpApp(tester, ProviderContainer(), signedIn: true);
    router.go(Routes.alertClosed(MockAlertRepository.noResponseId));
    await tester.pumpAndSettle();
    expect(find.text('알림을 닫았어요'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_location(router), Routes.alerts);
    expect(find.byType(AlertListScreen), findsOneWidget);
  });

  testWidgets('설정 > 와이파이 다시 설정은 등록 단계 없이 설정으로 돌아온다', (tester) async {
    final router = await _pumpApp(tester, ProviderContainer(), signedIn: true);
    router.go(Routes.settings);
    await tester.pumpAndSettle();

    await _tap(tester, find.text('기기 와이파이 다시 설정'));
    expect(_location(router), Routes.settingsWifi);
    expect(find.text('와이파이 다시 설정'), findsOneWidget);
    expect(find.text('기기 등록'), findsNothing);

    await _tap(tester, find.text('와이파이 설정 열기'));
    expect(_location(router), Routes.settings);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('로그아웃하면 로그인 화면으로 가고, 로그인 뒤 화면을 열 수 없다', (tester) async {
    final container = ProviderContainer();
    final router = await _pumpApp(tester, container, signedIn: true);
    router.go(Routes.settings);
    await tester.pumpAndSettle();

    await _tap(tester, find.text('로그아웃'));
    expect(container.read(authSessionProvider), isFalse);
    expect(_location(router), Routes.login);

    router.go(Routes.home);
    await tester.pumpAndSettle();
    expect(_location(router), Routes.login);
    router.go(Routes.alertDetail(MockAlertRepository.noResponseId));
    await tester.pumpAndSettle();
    expect(_location(router), Routes.login);
  });

  testWidgets('값이 없는 차트는 에러 없이 빈 칸으로 그린다', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            AppLineChart(series: [], height: 40),
            AppLineChart(
              series: [LineSeries(values: [], color: Colors.red)],
              height: 40,
            ),
            AppBarChart(values: [], height: 40),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
