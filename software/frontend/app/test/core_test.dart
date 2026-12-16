// 공통 규칙: 119 상시 표시(F7), 상태 이름·순서(PRD 8장), 차트, 설정 저장 실패.
import 'package:anbu_guardian/core/domain/household_status.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/widgets/badges.dart';
import 'package:anbu_guardian/core/widgets/charts/app_bar_chart.dart';
import 'package:anbu_guardian/core/widgets/charts/app_line_chart.dart';
import 'package:anbu_guardian/core/widgets/emergency_banner.dart';
import 'package:anbu_guardian/features/auth/domain/auth_repository.dart';
import 'package:anbu_guardian/features/auth/presentation/login_email_screen.dart';
import 'package:anbu_guardian/features/settings/data/mock_settings_repository.dart';
import 'package:anbu_guardian/features/settings/presentation/settings_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// 저장이 늘 실패하는 설정 mock
class _FailingSettingsRepository extends MockSettingsRepository {
  const _FailingSettingsRepository();

  @override
  Future<void> setNotifications({required bool on}) async =>
      throw Exception('offline');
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

  testWidgets('119 띠는 긴 화면에서도 스크롤 없이 늘 보인다 (F7)', (tester) async {
    for (final path in [
      Routes.home,
      Routes.alertDetail('a-102'),
      Routes.alertDetail('a-103'),
      Routes.activity,
      Routes.settings,
    ]) {
      // 앞 화면의 앱을 내린 뒤 새로 띄운다 (같은 홈 화면 위에 새 앱을 바로 올리면
      // 시험 도구의 접근성 정보 갱신이 어긋난다).
      await tester.pumpWidget(const SizedBox());
      await pumpApp(
        tester,
        ProviderContainer(),
        signedIn: true,
        location: path,
      );
      _expectBannerOnScreen(tester);
    }
  });

  testWidgets('탭 없는 화면의 119 띠가 시스템 내비게이션 바에 가리지 않는다', (tester) async {
    const navBar = 48.0;
    tester.view.padding = const FakeViewPadding(bottom: navBar);
    tester.view.viewPadding = const FakeViewPadding(bottom: navBar);
    await pumpApp(tester, ProviderContainer());
    expect(find.byType(LoginEmailScreen), findsOneWidget);
    _expectBannerOnScreen(tester, bottom: 800 - navBar);
  });

  testWidgets('설정 저장이 실패하면 스위치를 되돌리고 알려 준다', (tester) async {
    final container = ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(
          const _FailingSettingsRepository(),
        ),
      ],
    );
    await pumpApp(tester, container, signedIn: true, location: Routes.settings);
    final before = container.read(settingsProvider).value!.notificationsOn;

    await tap(tester, find.byType(Switch).first);
    expect(container.read(settingsProvider).value!.notificationsOn, before);
    expect(find.text('저장하지 못했어요. 잠시 뒤 다시 해 주세요.'), findsOneWidget);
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
