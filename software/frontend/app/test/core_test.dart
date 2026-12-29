// 공통 규칙: 위급할 때만 119 표시(F7), 상태 이름·순서(PRD 8장), 차트.
import 'package:anbu_guardian/core/domain/household_status.dart';
import 'package:anbu_guardian/core/router/app_shell.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/widgets/badges.dart';
import 'package:anbu_guardian/core/widgets/charts/app_bar_chart.dart';
import 'package:anbu_guardian/core/widgets/charts/app_line_chart.dart';
import 'package:anbu_guardian/core/widgets/emergency_banner.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/features/auth/domain/auth_repository.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/core/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:anbu_guardian/core/widgets/app_notice.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// 다른 보호자가 이미 닫은 알림
class _Closed extends MockAlertRepository {
  @override
  Future<AlertDetail> fetchDetail(String alertId) async =>
      (await super.fetchDetail(alertId)).withState(AlertState.closed);
}

/// 확인 요청이 실패함
class _AckFails extends MockAlertRepository {
  @override
  Future<void> acknowledge(String alertId) async => throw Exception('offline');
}

/// 인터넷이 끊겨 알림을 읽지 못함
class _Unreachable extends MockAlertRepository {
  @override
  Future<AlertDetail> fetchDetail(String alertId) async =>
      throw Exception('offline');
}

/// 홈을 읽지 못함
class _HomeFails extends MockHomeRepository {
  const _HomeFails(this.error);

  final Object error;

  @override
  Future<HomeState> fetchHome(String? householdId) async => throw error;
}

/// [household]를 고른 뒤 [path]를 연다 (로그인하면 고른 가구가 지워지므로 그 뒤에 고른다)
Future<void> _open(
  WidgetTester tester,
  String path, {
  String? household,
  bool signedIn = true,
}) async {
  final container = ProviderContainer();
  await pumpApp(tester, container, signedIn: signedIn);
  if (household != null) {
    container.read(selectedHouseholdProvider.notifier).select(household);
  }
  await goTo(tester, container, path);
}

/// 119 띠가 화면 안에 보이는지 (스크롤하지 않고)
void _expectBannerOnScreen(WidgetTester tester, {double bottom = 800}) {
  final banner = find.byType(EmergencyBanner);
  expect(banner, findsOneWidget);
  final rect = tester.getRect(banner);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(bottom));
}

void main() {
  test('가구 상태 이름·순서가 PRD 8장과 같다', () {
    expect(HouseholdStatus.values.map((s) => s.name), [
      'emergency',
      'alert',
      'offline',
      'checking',
      'normal',
    ]);
    expect(HouseholdStatus.values.map(StatusBadge.labelOf), [
      '비상',
      '알림',
      '연결 끊김',
      '확인 중',
      '정상',
    ]);
  });

  test('메일 주소를 가린다', () {
    expect(maskEmail('guardian@example.com'), 'g•••@example.com');
    expect(maskEmail('a@b.co'), 'a•••@b.co');
    expect(maskEmail(''), '');
    expect(maskEmail('@example.com'), '');
  });

  testWidgets('119 띠는 진행 중인 알림에서만, 스크롤 없이 보인다 (F7)', (tester) async {
    // 대답 없음 알림 상세(B5)와 알림 상태의 홈
    for (final (path, household) in [
      (Routes.alertDetail(MockAlertRepository.noResponseId), null),
      (Routes.home, MockHomeRepository.alertId),
    ]) {
      // 앞 화면의 앱을 내린 뒤 새로 띄운다 (같은 홈 화면 위에 새 앱을 바로 올리면
      // 시험 도구의 접근성 정보 갱신이 어긋난다).
      await tester.pumpWidget(const SizedBox());
      await _open(tester, path, household: household);
      _expectBannerOnScreen(tester);
    }
  });

  testWidgets('위급하지 않은 화면에는 119 띠가 없다', (tester) async {
    for (final (path, household, signedIn) in [
      (Routes.textSize, null, false),
      (Routes.login, null, false),
      (Routes.loginCode, null, false),
      (Routes.notifications, null, true),
      (Routes.registerQr, null, true),
      (Routes.registerInfo, null, true),
      (Routes.registerWifi, null, true),
      (Routes.registerVoice, null, true),
      (Routes.registerDone, null, true),
      (Routes.home, MockHomeRepository.normalId, true),
      (Routes.home, MockHomeRepository.checkingId, true),
      (Routes.home, MockHomeRepository.offlineId, true),
      (Routes.alerts, null, true),
      (Routes.alertClosed(MockAlertRepository.noResponseId), null, true),
      (Routes.activity, null, true),
      (Routes.settings, null, true),
      (Routes.voice, null, true),
      (Routes.voiceRecord, null, true),
      (Routes.settingsWifi, null, true),
      (Routes.settingsProfile, null, true),
      (Routes.settingsTextSize, null, true),
      (Routes.settingsPrivacy, null, true),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _open(tester, path, household: household, signedIn: signedIn);
      expect(find.byType(EmergencyBanner), findsNothing, reason: path);
    }
  });

  testWidgets('비상(B6·B9)은 띠 대신 119 버튼이 먼저 있다', (tester) async {
    for (final (path, household) in [
      (Routes.alertDetail(MockAlertRepository.emergencyId), null),
      (Routes.home, MockHomeRepository.emergencyId),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await _open(tester, path, household: household);
      expect(find.byType(EmergencyBanner), findsNothing, reason: path);
      final call = find.text('119에 전화하기');
      expect(call, findsOneWidget, reason: path);
      expect(tester.getRect(call).bottom, lessThan(800), reason: path);
    }
  });

  testWidgets('작은 폰에서 글자를 2배로 키워도 비상의 119 버튼이 첫 화면에 있다', (tester) async {
    for (final (path, household) in [
      (Routes.alertDetail(MockAlertRepository.emergencyId), null),
      (Routes.home, MockHomeRepository.emergencyId),
    ]) {
      await tester.pumpWidget(const SizedBox());
      final container = ProviderContainer();
      final router = await pumpApp(
        tester,
        container,
        signedIn: true,
        textScale: 2,
      );
      tester.view.physicalSize = const Size(360, 640);
      if (household != null) {
        container.read(selectedHouseholdProvider.notifier).select(household);
      }
      router.go(path);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('119에 전화하기')).bottom,
        lessThan(tester.getRect(find.byType(AppBottomNav)).top),
        reason: path,
      );
    }
  });

  testWidgets('비상에서 처리가 실패한 안내가 떠 있어도 119를 바로 누를 수 있다', (tester) async {
    final calls = <String>[];
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      calls.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    for (final (path, household) in [
      (Routes.alertDetail(MockAlertRepository.emergencyId), null),
      (Routes.home, MockHomeRepository.emergencyId),
    ]) {
      for (final size in const [Size(360, 640), Size(320, 568)]) {
        for (final scale in [1.0, 1.5, 1.69, 2.0]) {
          final reason = '$path ${size.width} $scale배';
          await tester.pumpWidget(const SizedBox());
          final container = ProviderContainer(
            overrides: [alertRepositoryProvider.overrideWithValue(_AckFails())],
          );
          final router = await pumpApp(
            tester,
            container,
            signedIn: true,
            textScale: scale,
          );
          tester.view.physicalSize = size;
          if (household != null) {
            container
                .read(selectedHouseholdProvider.notifier)
                .select(household);
          }
          router.go(path);
          await tester.pumpAndSettle();
          await tap(tester, find.text('확인했어요'));
          expect(find.byType(AppNotice), findsOneWidget, reason: reason);
          // 화면을 맨 위로 올려 둔 채 (비상을 열면 보이는 자리)
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pump();
          calls.clear();
          await tester.tap(find.text('119에 전화하기'));
          await tester.pump();
          expect(calls, ['tel:119'], reason: reason);
        }
      }
    }
  });

  testWidgets('알림을 불러오지 못해도 119 띠는 있다', (tester) async {
    await pumpApp(
      tester,
      ProviderContainer(
        overrides: [alertRepositoryProvider.overrideWithValue(_Unreachable())],
      ),
      signedIn: true,
      location: Routes.alertDetail(MockAlertRepository.emergencyId),
    );
    expect(find.text('119에 전화하기'), findsNothing);
    expect(find.byType(EmergencyBanner), findsOneWidget);
  });

  testWidgets('홈을 읽지 못하면 119 띠를 보이고, 가구가 없으면 두지 않는다', (tester) async {
    for (final (error, banner) in [
      (Exception('offline'), findsOneWidget),
      (const NoHouseholdException(), findsNothing),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [
            homeRepositoryProvider.overrideWithValue(_HomeFails(error)),
          ],
        ),
        signedIn: true,
        location: Routes.home,
      );
      expect(find.byType(EmergencyBanner), banner, reason: '$error');
    }
  });

  testWidgets('닫힌 알림의 상세에는 119 띠가 없다', (tester) async {
    final container = ProviderContainer(
      overrides: [alertRepositoryProvider.overrideWithValue(_Closed())],
    );
    await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(MockAlertRepository.noResponseId),
    );
    expect(find.text('이미 닫힌 알림이에요'), findsOneWidget);
    expect(find.byType(EmergencyBanner), findsNothing);
    // 닫힌 비상에는 큰 119 버튼도 없다
    await goTo(
      tester,
      container,
      Routes.alertDetail(MockAlertRepository.emergencyId),
    );
    expect(find.text('비상 버튼을 눌렀어요'), findsOneWidget);
    expect(find.text('119에 전화하기'), findsNothing);
    expect(find.byType(EmergencyBanner), findsNothing);
  });

  testWidgets('119 띠가 시스템 내비게이션 바와 하단 탭에 가리지 않는다', (tester) async {
    const navBar = 48.0;
    tester.view.padding = const FakeViewPadding(bottom: navBar);
    tester.view.viewPadding = const FakeViewPadding(bottom: navBar);
    await pumpApp(
      tester,
      ProviderContainer(),
      signedIn: true,
      location: Routes.alertDetail(MockAlertRepository.noResponseId),
    );
    final tabs = tester.getRect(find.byType(AppBottomNav));
    _expectBannerOnScreen(tester, bottom: tabs.top);
    expect(tabs.bottom, lessThanOrEqualTo(800));
  });

  testWidgets('A1 로고는 teal 상자 안의 "집 + 빛"이고, 길게 누르면 개발용 화면 목록', (tester) async {
    final router = await pumpApp(tester, ProviderContainer());
    final logo = find.byType(AppLogo);
    expect(logo, findsOneWidget);
    expect(tester.getSize(logo), const Size(52, 52));
    final svg = tester.widget<SvgPicture>(
      find.descendant(of: logo, matching: find.byType(SvgPicture)),
    );
    expect(svg.width, 36);
    final file = await rootBundle.loadString(AppLogo.asset);
    expect(file, contains('#FBBF24'));
    await tester.longPress(logo);
    await tester.pumpAndSettle();
    expect(router.state.matchedLocation, Routes.dev);
  });

  testWidgets('값이 없거나 하나뿐이거나 모두 같은 차트도 에러 없이 그린다', (tester) async {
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
            AppLineChart(
              series: [
                LineSeries(values: [3], color: Colors.red),
              ],
              height: 40,
            ),
            AppLineChart(
              series: [
                LineSeries(values: [5, 5, 5], color: Colors.red),
              ],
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
