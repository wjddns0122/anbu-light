// 보호자는 50~60대일 수 있어 시스템 글자 크기를 키운다 (README 디자인 규칙).
// 글자를 2배로 키워도 화면이 넘치거나 잘리지 않는지 본다.
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

const _scale = 2.0;

void main() {
  final signedOut = [Routes.login, Routes.loginCode];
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
  ];

  for (final path in signedOut) {
    testWidgets('글자 2배: $path', (tester) async {
      await pumpApp(
        tester,
        ProviderContainer(),
        location: path,
        textScale: _scale,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final path in signedIn) {
    testWidgets('글자 2배: $path', (tester) async {
      await pumpApp(
        tester,
        ProviderContainer(),
        signedIn: true,
        location: path,
        textScale: _scale,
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
    testWidgets('글자 2배: 홈 $id', (tester) async {
      final container = ProviderContainer();
      final router = await pumpApp(
        tester,
        container,
        signedIn: true,
        textScale: _scale,
      );
      container.read(selectedHouseholdProvider.notifier).select(id);
      router.go(Routes.home);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
