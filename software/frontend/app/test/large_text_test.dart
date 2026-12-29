// 보호자는 50~60대일 수 있어 시스템 글자 크기를 키운다 (README 디자인 규칙).
// 글자를 2배로 키워도 화면이 넘치거나 잘리지 않는지 본다.
// 앱에서 "아주 크게"(A0)를 고르면 휴대폰 배율에 1.3을 곱하고 2배에서 멈춘다.
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/text_size/domain/text_size.dart';
import 'package:anbu_guardian/features/text_size/presentation/text_size_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// (휴대폰 배율, 앱에서 고른 크기, 시험 이름)
const _cases = [
  (2.0, TextSize.normal, '글자 2배'),
  (1.5, TextSize.extraLarge, '휴대폰 1.5배 × 아주 크게'),
  (2.0, TextSize.extraLarge, '휴대폰 2배 × 아주 크게'),
];

void main() {
  for (final (scale, size, name) in _cases) {
    _screens(scale, size, name);
  }
}

void _screens(double scale, TextSize size, String name) {
  ProviderContainer container() => ProviderContainer(
    overrides: [savedTextSizeProvider.overrideWithValue(size)],
  );
  final signedOut = [Routes.textSize, Routes.login, Routes.loginCode];
  final signedIn = [
    Routes.notifications,
    Routes.registerQr,
    Routes.registerInfo,
    Routes.registerWifi,
    Routes.registerVoice,
    Routes.registerDone,
    Routes.alerts,
    Routes.alertDetail(MockAlertRepository.noResponseId),
    Routes.alertDetail(MockAlertRepository.emergencyId),
    Routes.alertClosed(MockAlertRepository.noResponseId),
    Routes.activity,
    Routes.settings,
    Routes.voice,
    Routes.voiceRecord,
    Routes.settingsWifi,
    Routes.settingsNotifications,
    Routes.settingsProfile,
    Routes.settingsTextSize,
    Routes.settingsLife,
    Routes.settingsPrivacy,
  ];

  for (final path in signedOut) {
    testWidgets('$name: $path', (tester) async {
      await pumpApp(
        tester,
        container(),
        location: path,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final path in signedIn) {
    testWidgets('$name: $path', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: path,
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final id in [
    MockHomeRepository.normalId,
    MockHomeRepository.checkingId,
    MockHomeRepository.offlineId,
    MockHomeRepository.alertId,
    MockHomeRepository.emergencyId,
  ]) {
    testWidgets('$name: 홈 $id', (tester) async {
      final c = container();
      final router = await pumpApp(
        tester,
        c,
        signedIn: true,
        textScale: scale,
      );
      c.read(selectedHouseholdProvider.notifier).select(id);
      router.go(Routes.home);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
