// 푸시 받기(F5): 토큰 등록·해제, 알림 권한, 알림을 눌러 상세 열기
import 'dart:async';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/features/device_registration/presentation/qr_scan_screen.dart';
import 'package:anbu_guardian/features/auth/domain/auth_repository.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/auth/presentation/login_email_screen.dart';
import 'package:anbu_guardian/features/push/domain/push_service.dart';
import 'package:anbu_guardian/features/push/presentation/push_providers.dart';
import 'package:anbu_guardian/features/voice_push/presentation/voice_push_record_screen.dart';
import 'package:flutter/services.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

class FakePushMessaging implements PushMessaging {
  FakePushMessaging({this.currentToken = 'token-1', this.initialAlertId});

  /// true면 토큰을 묻는 요청이 끝나지 않는다 (오프라인의 FCM)
  bool tokenHangs = false;

  String? currentToken;
  String? initialAlertId;
  int permissionAsked = 0;
  final refreshes = StreamController<String>.broadcast();
  final opened = StreamController<String>.broadcast();

  int tests = 0;

  @override
  Future<bool> showTest() async {
    tests++;
    return true;
  }

  @override
  Future<bool> requestPermission() async {
    permissionAsked++;
    return true;
  }

  @override
  Future<String?> token() =>
      tokenHangs ? Completer<String?>().future : Future.value(currentToken);

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Stream<String> get openedAlertIds => opened.stream;

  final foreground = StreamController<void>.broadcast();

  @override
  Stream<void> get received => foreground.stream;

  @override
  Future<String?> takeInitialAlertId() async {
    final id = initialAlertId;
    initialAlertId = null;
    return id;
  }
}

/// 서버 함수 호출을 순서대로 적는다.
class FakeRegistry implements PushTokenRegistry {
  FakeRegistry(this.log, {this.fail = false});

  final List<String> log;
  bool fail;

  /// 있으면 등록 요청이 이것이 끝날 때까지 서버에 닿지 않는다
  Completer<void>? registerGate;

  @override
  Future<void> register(String token) async {
    await registerGate?.future;
    if (fail) throw Exception('offline');
    log.add('register $token');
  }

  @override
  Future<void> unregister(String token) async {
    if (fail) throw Exception('offline');
    log.add('unregister $token');
  }
}

class LoggingAuthRepository implements AuthRepository {
  LoggingAuthRepository(this.log, {this.signedIn = false});

  final List<String> log;

  @override
  final bool signedIn;

  @override
  Stream<bool> get signedInChanges => const Stream.empty();

  @override
  Future<void> requestCode(String email) async {}

  @override
  Future<bool> verifyCode(String email, String code) async => true;

  @override
  Future<void> signOut() async => log.add('signOut');
}

ProviderContainer pushContainer({
  required FakePushMessaging messaging,
  required List<String> log,
  bool signedIn = false,
  bool failRegistry = false,
}) => ProviderContainer(
  overrides: [
    authRepositoryProvider.overrideWithValue(
      LoggingAuthRepository(log, signedIn: signedIn),
    ),
    pushMessagingProvider.overrideWithValue(messaging),
    pushTokenRegistryProvider.overrideWithValue(
      FakeRegistry(log, fail: failRegistry),
    ),
  ],
);

void main() {
  test('푸시 data에서 alert_id를 꺼낸다', () {
    expect(alertIdOf({'alert_id': 'a-1', 'kind': 'emergency'}), 'a-1');
    expect(alertIdOf({'alert_id': ''}), isNull);
    expect(alertIdOf({'kind': 'offline'}), isNull);
  });

  testWidgets('로그인 전에는 토큰을 등록하지 않는다', (tester) async {
    final log = <String>[];
    await pumpApp(
      tester,
      pushContainer(messaging: FakePushMessaging(), log: log),
    );
    expect(log, isEmpty);
  });

  testWidgets('로그인하면 토큰을 등록하고, 바뀐 토큰도 등록한다', (tester) async {
    final log = <String>[];
    final messaging = FakePushMessaging();
    final container = pushContainer(messaging: messaging, log: log);
    await pumpApp(tester, container);

    container.read(authSessionProvider.notifier).signIn();
    await tester.pumpAndSettle();
    expect(log, ['register token-1']);

    messaging.refreshes.add('token-2');
    await tester.pumpAndSettle();
    expect(log, ['register token-1', 'register token-2']);
  });

  testWidgets('세션이 남아 있으면 앱을 열 때 토큰을 등록한다', (tester) async {
    final log = <String>[];
    await pumpApp(
      tester,
      pushContainer(messaging: FakePushMessaging(), log: log, signedIn: true),
    );
    expect(log, ['register token-1']);
  });

  testWidgets('로그아웃하기 전에 토큰을 해제하고, 그 뒤에는 바뀐 토큰을 등록하지 않는다', (tester) async {
    final log = <String>[];
    final messaging = FakePushMessaging();
    final container = pushContainer(
      messaging: messaging,
      log: log,
      signedIn: true,
    );
    final router = await pumpApp(tester, container);

    await container.read(authSessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(log, ['register token-1', 'unregister token-1', 'signOut']);
    expect(locationOf(router), Routes.login);

    messaging.refreshes.add('token-2');
    await tester.pumpAndSettle();
    expect(log.last, 'signOut');
  });

  testWidgets('이번에 등록하지 못했어도 로그아웃 전에 폰의 토큰을 해제한다', (tester) async {
    final log = <String>[];
    final registry = FakeRegistry(log, fail: true);
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          LoggingAuthRepository(log, signedIn: true),
        ),
        pushMessagingProvider.overrideWithValue(FakePushMessaging()),
        pushTokenRegistryProvider.overrideWithValue(registry),
      ],
    );
    await pumpApp(tester, container); // 오프라인으로 열어 등록 실패
    expect(log, isEmpty);

    registry.fail = false; // 다시 연결됨 (예전 실행에서 등록한 토큰이 서버에 남아 있음)
    await container.read(authSessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(log, ['unregister token-1', 'signOut']);
  });

  testWidgets('오프라인이라 토큰을 못 받아도 로그아웃은 5초 안에 된다', (tester) async {
    final log = <String>[];
    final messaging = FakePushMessaging();
    final container = pushContainer(
      messaging: messaging,
      log: log,
      signedIn: true,
      failRegistry: true, // 이번 실행에서 등록 실패
    );
    await pumpApp(tester, container);

    messaging.tokenHangs = true;
    var done = false;
    container
        .read(authSessionProvider.notifier)
        .signOut()
        .then((_) => done = true);
    await tester.pump(const Duration(seconds: 4));
    expect(done, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(log, ['signOut']);
    expect(container.read(authSessionProvider), isFalse);
  });

  testWidgets('등록 요청이 가는 중에 로그아웃하면 등록이 끝난 뒤에 해제한다', (tester) async {
    final log = <String>[];
    final registry = FakeRegistry(log)..registerGate = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          LoggingAuthRepository(log, signedIn: true),
        ),
        pushMessagingProvider.overrideWithValue(FakePushMessaging()),
        pushTokenRegistryProvider.overrideWithValue(registry),
      ],
    );
    await pumpApp(tester, container); // 등록 요청이 서버로 가는 중

    final signOut = container.read(authSessionProvider.notifier).signOut();
    await tester.pump();
    expect(log, isEmpty); // 해제를 먼저 보내지 않는다

    registry.registerGate!.complete();
    await signOut;
    await tester.pumpAndSettle();
    expect(log, ['register token-1', 'unregister token-1', 'signOut']);
  });

  testWidgets('바뀐 토큰 알림에 오류가 와도 앱은 계속 돌고 이유를 남긴다', (tester) async {
    final messaging = FakePushMessaging();
    final container = pushContainer(
      messaging: messaging,
      log: [],
      signedIn: true,
    );
    await pumpApp(tester, container);
    messaging.refreshes.addError(Exception('fcm'));
    await tester.pumpAndSettle();
    expect(
      container.read(pushTokenSyncProvider).lastError,
      contains('바뀐 토큰을 받지 못함'),
    );
  });

  testWidgets('토큰 등록·해제가 실패해도 로그인·로그아웃은 된다', (tester) async {
    final log = <String>[];
    final container = pushContainer(
      messaging: FakePushMessaging(),
      log: log,
      signedIn: true,
      failRegistry: true,
    );
    final router = await pumpApp(tester, container);
    expect(locationOf(router), Routes.home);

    await container.read(authSessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    expect(log, ['signOut']);
    expect(container.read(authSessionProvider), isFalse);
  });

  testWidgets('A3 "알림 허용하고 계속"은 알림 권한을 묻고 다음 화면으로 간다', (tester) async {
    final messaging = FakePushMessaging();
    await pumpApp(
      tester,
      pushContainer(messaging: messaging, log: [], signedIn: true),
      location: Routes.notifications,
    );
    await tap(tester, find.text('알림 허용하고 계속'));
    expect(messaging.permissionAsked, 1);
    expect(find.byType(QrScanScreen), findsOneWidget);
  });

  testWidgets('앱이 켜져 있을 때 푸시가 오면 홈을 바로 다시 읽는다', (tester) async {
    final messaging = FakePushMessaging();
    final container = pushContainer(
      messaging: messaging,
      log: [],
      signedIn: true,
    );
    await pumpApp(tester, container);
    var reads = 0;
    container.listen(homeStateProvider, (_, v) {
      if (v.isLoading) reads++;
    });
    messaging.foreground.add(null);
    await tester.pumpAndSettle();
    expect(reads, 1);
  });

  testWidgets('알림을 눌러 열면 그 알림의 상세를 연다', (tester) async {
    final messaging = FakePushMessaging();
    final router = await pumpApp(
      tester,
      pushContainer(messaging: messaging, log: [], signedIn: true),
    );
    messaging.opened.add('a-102');
    await tester.pumpAndSettle();
    expectAlertDetail(tester, 'a-102');

    // 뒤로 가면 원래 화면(홈)
    await tap(tester, find.byTooltip('뒤로'));
    expect(locationOf(router), Routes.home);
    expect(find.byType(AlertDetailScreen), findsNothing);
  });

  for (final (name, button, screen) in [
    ('녹음', '음성 보내기', VoicePushRecordScreen),
    ('기기 등록', null, QrScanScreen),
  ]) {
    testWidgets('홈에서 연 $name 화면 위로 누른 알림이 보이고, 닫으면 보던 화면이다', (tester) async {
      final messaging = FakePushMessaging();
      final router = await pumpApp(
        tester,
        pushContainer(messaging: messaging, log: [], signedIn: true),
      );
      if (button != null) {
        await tap(tester, find.text(button));
      } else {
        unawaited(router.push(Routes.registerQr));
        await tester.pumpAndSettle();
      }
      expect(find.byType(screen), findsOneWidget);
      for (final id in ['a-102', 'a-101']) {
        messaging.opened.add(id);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectAlertDetail(tester, id);
      }
      await tap(tester, find.byTooltip('뒤로'));
      expectAlertDetail(tester, 'a-102');
      await tap(tester, find.byTooltip('뒤로'));
      expect(tester.takeException(), isNull);
      expect(find.byType(screen), findsOneWidget);
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('전화 걸기'), findsOneWidget);
    });
  }

  testWidgets('개발용 화면 목록에서 푸시 토큰을 복사한다 (Firebase 시험 메시지용)', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpApp(
      tester,
      pushContainer(messaging: FakePushMessaging(), log: []),
      location: Routes.dev,
    );
    await tap(tester, find.textContaining('푸시 토큰 복사'));
    expect(copied, 'token-1');
    expect(find.text('푸시 토큰을 복사했어요.'), findsOneWidget);
  });

  testWidgets('개발용 화면 목록에 서버 등록 상태를 보인다', (tester) async {
    final log = <String>[];
    await pumpApp(
      tester,
      pushContainer(messaging: FakePushMessaging(), log: log, signedIn: true),
      location: Routes.dev,
    );
    expect(find.text('서버에 토큰 등록됨'), findsOneWidget);
  });

  testWidgets('서버 등록이 실패하면 개발용 화면 목록에 이유를 보인다', (tester) async {
    await pumpApp(
      tester,
      pushContainer(
        messaging: FakePushMessaging(),
        log: [],
        signedIn: true,
        failRegistry: true,
      ),
      location: Routes.dev,
    );
    expect(find.textContaining('서버 등록 실패: Exception: offline'), findsOneWidget);
  });

  testWidgets('Firebase 설정 없이 빌드했으면 토큰이 없다고 알린다', (tester) async {
    await pumpApp(
      tester,
      pushContainer(messaging: FakePushMessaging(currentToken: null), log: []),
      location: Routes.dev,
    );
    await tap(tester, find.textContaining('푸시 토큰 복사'));
    expect(find.textContaining('푸시 토큰이 없어요'), findsOneWidget);
  });

  testWidgets('로그인 전에 알림을 눌러 열면 로그인 화면 하나만 보인다', (tester) async {
    final messaging = FakePushMessaging();
    final router = await pumpApp(
      tester,
      pushContainer(messaging: messaging, log: []),
    );
    messaging.opened.add('a-102');
    await tester.pumpAndSettle();
    expect(locationOf(router), Routes.login);
    expect(find.byType(LoginEmailScreen), findsOneWidget);
    expect(router.canPop(), isFalse);
  });

  testWidgets('전에 열어 본 알림도 푸시로 열면 서버에서 다시 읽는다', (tester) async {
    final messaging = FakePushMessaging();
    var reads = 0;
    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(
          LoggingAuthRepository([], signedIn: true),
        ),
        pushMessagingProvider.overrideWithValue(messaging),
        alertRepositoryProvider.overrideWithValue(
          _CountingAlertRepository(() => reads++),
        ),
      ],
    );
    await pumpApp(tester, container);
    messaging.opened.add('a-102');
    await tester.pumpAndSettle();
    expect(reads, 1);

    await tap(tester, find.byTooltip('뒤로'));
    messaging.opened.add('a-102');
    await tester.pumpAndSettle();
    expect(reads, 2);
  });

  testWidgets('꺼진 앱을 알림을 눌러 열면 그 알림의 상세를 연다', (tester) async {
    final router = await pumpApp(
      tester,
      pushContainer(
        messaging: FakePushMessaging(initialAlertId: 'a-102'),
        log: [],
        signedIn: true,
      ),
    );
    expectAlertDetail(tester, 'a-102');
    expect(locationOf(router), Routes.home); // 상세는 홈 위에 쌓인다
  });
}

void expectAlertDetail(WidgetTester tester, String id) {
  final screen = tester.widget<AlertDetailScreen>(
    find.byType(AlertDetailScreen),
  );
  expect(screen.alertId, id);
}

/// 상세를 몇 번 읽었는지 센다
class _CountingAlertRepository extends MockAlertRepository {
  _CountingAlertRepository(this.onRead);

  final void Function() onRead;

  @override
  Future<AlertDetail> fetchDetail(String alertId) {
    onRead();
    return super.fetchDetail(alertId);
  }
}
