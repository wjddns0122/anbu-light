// 기기 등록(F10): QR·직접 입력, 서버 오류, 다시 누르기, 첫 소식 기다리기
import 'dart:async';
import 'dart:convert';

import 'package:anbu_guardian/core/platform/system_settings.dart';
import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/core/server_read.dart';
import 'package:anbu_guardian/core/widgets/app_button.dart';
import 'package:anbu_guardian/features/device_registration/data/supabase_registration_repository.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_models.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_repository.dart';
import 'package:anbu_guardian/features/device_registration/presentation/household_info_screen.dart';
import 'package:anbu_guardian/features/device_registration/presentation/qr_scan_screen.dart';
import 'package:anbu_guardian/features/device_registration/presentation/registration_providers.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/device_registration/presentation/widgets/qr_viewfinder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

const _qr = 'anbu-light://device/anbu-009?c=ABCDEFGHJKLMNPQR';
const _claim = DeviceClaim(deviceId: 'anbu-009', code: 'ABCDEFGHJKLMNPQR');

class _FakeRepo implements RegistrationRepository {
  final calls = <String>[];
  Object? error;
  bool hang = false;
  bool registered = false;
  Completer<bool>? household;

  /// 값이 있으면 등록 요청이 이것을 기다린다
  Completer<void>? registering;
  DateTime? lastSeenAt;
  DateTime? installedAt;
  bool readFails = false;

  @override
  Future<bool> hasHousehold() async => household?.future ?? registered;

  @override
  Future<void> updateName(String name) async => calls.add('name $name');

  @override
  Future<String> register(DeviceClaim claim, String alias) async {
    calls.add('register ${claim.deviceId} ${claim.code} $alias');
    if (hang) return Completer<String>().future;
    await registering?.future;
    if (error case final e?) throw e;
    return MockHomeRepository.checkingId;
  }

  @override
  Future<RegisteredHousehold?> fetchHousehold(String? id) async {
    if (readFails) throw Exception('offline');
    return RegisteredHousehold(
      householdId: id ?? 'h1',
      alias: '하계동 E',
      deviceId: 'anbu-009',
      lastSeenAt: lastSeenAt,
      installedAt: installedAt,
    );
  }
}

class _NoHome implements HomeRepository {
  @override
  Future<HomeState> fetchHome(String? householdId) async =>
      throw const NoHouseholdException();
}

/// 카메라 대신 [code]를 한 번에 여러 번 읽는 칸
ProviderContainer _container(_FakeRepo repo, {String code = _qr}) =>
    ProviderContainer(
      overrides: [
        registrationRepositoryProvider.overrideWithValue(repo),
        qrScannerProvider.overrideWithValue(
          (onCode) => TextButton(
            onPressed: () => [onCode(code), onCode(code)],
            child: const Text('비추기'),
          ),
        ),
      ],
    );

Finder _field(int i) => find.byType(TextField).at(i);

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label)).onPressed !=
    null;

SupabaseRegistrationRepository _server(
  http.Response Function(http.Request) respond,
) => SupabaseRegistrationRepository(
  SupabaseClient(
    'https://example.supabase.co',
    'sb_publishable_test',
    httpClient: MockClient((r) async => respond(r)),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  ),
);

http.Response _json(http.Request r, Object? body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      request: r,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _refuse(http.Request r, String key, [String code = 'P0001']) =>
    _json(r, {'code': code, 'message': key}, 400);

void main() {
  group('QR과 직접 입력', () {
    test('안부등 QR에서 기기 ID와 등록 코드를 읽는다', () {
      final c = DeviceClaim.fromQr(_qr)!;
      expect((c.deviceId, c.code), ('anbu-009', 'ABCDEFGHJKLMNPQR'));
      // 기기 ID는 대소문자를 가린다
      expect(
        DeviceClaim.fromQr(
          'anbu-light://device/Anbu_1?c=ABCDEFGHJKLMNPQR',
        )?.deviceId,
        'Anbu_1',
      );
    });

    test('다른 QR은 읽지 않는다', () {
      for (final raw in [
        '',
        'https://example.com',
        'WIFI:S:home;T:WPA;P:x;;',
        'anbu-light://device/anbu-009',
        'anbu-light://device/anbu-009?c=SHORT',
        'anbu-light://device/?c=ABCDEFGHJKLMNPQR',
        'anbu-light://device/a/b?c=ABCDEFGHJKLMNPQR',
        'anbu-light://device/%E0%A4%A?c=ABCDEFGHJKLMNPQR',
        'anbu-light://device/%FF?c=ABCDEFGHJKLMNPQR',
        'anbu-light://other/anbu-009?c=ABCDEFGHJKLMNPQR',
        // 라벨 프로그램(qr_label.py)이 만들지 않는 모양
        'anbu-light://device/anbu-009?c=abcdefghjklmnpqr',
        'anbu-light://device/anbu-009?c=ABCD-EFGH-JKLM-NPQR',
        'anbu-light://device/anbu-009?c=ABCDEFGHJKLMNP01',
        'anbu-light://device/anbu-009?c=ABCDEFGHJKLMNPQRS',
        'anbu-light://device/anbu-009?c=ABCDEFGHJKLMNPQR&x=1',
        'anbu-light://device/anbu-009?x=1&c=ABCDEFGHJKLMNPQR',
        'anbu-light://device/anbu%2D009?c=ABCDEFGHJKLMNPQR',
        'ANBU-LIGHT://device/anbu-009?c=ABCDEFGHJKLMNPQR',
        ' $_qr',
        '$_qr\n',
        'anbu-light://device/${'a' * 33}?c=ABCDEFGHJKLMNPQR',
      ]) {
        expect(DeviceClaim.fromQr(raw), isNull, reason: raw);
      }
      // 기기 ID는 32자까지
      expect(
        DeviceClaim.fromQr(
          'anbu-light://device/${'a' * 32}?c=ABCDEFGHJKLMNPQR',
        )?.deviceId,
        'a' * 32,
      );
    });

    test('여러 QR이 함께 보이면 안부등 것을 고른다', () {
      expect(DeviceClaim.pickQr(['https://example.com', _qr]), _qr);
      expect(DeviceClaim.pickQr(['a', 'b']), 'a');
      expect(DeviceClaim.pickQr([]), isNull);
    });

    test('라벨을 보고 끊어 쓰거나 소문자로 써도 된다', () {
      final c = DeviceClaim.fromInput(' anbu-009 ', 'abcd-efgh jklm-npqr')!;
      expect((c.deviceId, c.code), ('anbu-009', 'ABCDEFGHJKLMNPQR'));
      expect(DeviceClaim.fromInput('기기', 'ABCDEFGHJKLMNPQR'), isNull);
      // 0·1은 등록 코드에 없다
      expect(DeviceClaim.fromInput('anbu-009', 'ABCDEFGHJKLMNP01'), isNull);
    });
  });

  group('서버', () {
    test('등록하면 새 가구 ID를 준다', () async {
      late http.Request sent;
      final repo = _server((r) {
        sent = r;
        return _json(r, 'h-new');
      });
      expect(await repo.register(_claim, '하계동 E'), 'h-new');
      expect(sent.url.path, '/rest/v1/rpc/register_device');
      expect(jsonDecode(sent.body), {
        'p_device_id': 'anbu-009',
        'p_claim_code': 'ABCDEFGHJKLMNPQR',
        'p_household_alias': '하계동 E',
      });
    });

    test('이미 내 가구에 등록된 기기면 성공으로 본다', () async {
      final repo = _server((r) {
        if (r.url.path.endsWith('register_device')) {
          return _refuse(r, 'device_taken');
        }
        expect(r.url.queryParameters['device_id'], 'eq.anbu-009');
        return _json(r, [
          {'household_id': 'h-mine'},
        ]);
      });
      expect(await repo.register(_claim, '하계동 E'), 'h-mine');
    });

    for (final (key, code, text) in [
      ('device_taken', 'P0001', '이미 다른 가구에 등록된'),
      ('claim_failed', 'P0001', '등록 코드가 맞지 않아요'),
      ('not_guardian', 'P0001', '보호자 계정만'),
      ('invalid_input', 'P0001', '30자'),
      ('not found', 'PGRST202', '준비 중'),
      ('boom', 'XX000', '잠시 뒤 다시'),
    ]) {
      test('$key 오류를 보호자가 읽을 글로 바꾼다', () async {
        final repo = _server(
          (r) => r.url.path.endsWith('register_device')
              ? _refuse(r, key, code)
              : _json(r, <Object>[]),
        );
        await expectLater(
          repo.register(_claim, '하계동 E'),
          throwsA(
            isA<RegistrationException>().having(
              (e) => e.message,
              'message',
              contains(text),
            ),
          ),
        );
      });
    }

    test('고른 가구를 주고, 없으면 첫 가구, 가구가 없으면 null이다', () async {
      Map<String, Object?> row(String id, String? seen) => {
        'household_id': id,
        'alias': '별칭 $id',
        'device_id': seen == null ? null : 'anbu-$id',
        'last_seen_at': seen,
      };
      final repo = _server(
        (r) => _json(
          r,
          r.url.path.endsWith('device_assignments')
              ? [
                  {'valid_from': '2026-12-24T00:59:00Z'},
                ]
              : [row('1', '2026-12-24T01:00:00Z'), row('2', null)],
        ),
      );
      final two = (await repo.fetchHousehold('2'))!;
      expect((two.alias, two.deviceId, two.lastSeenAt), ('별칭 2', null, null));
      final first = (await repo.fetchHousehold('x'))!;
      expect(first.deviceId, 'anbu-1');
      expect(first.installedAt, DateTime.utc(2026, 12, 24, 0, 59));
      expect(await repo.hasHousehold(), isTrue);

      final none = _server((r) => _json(r, <Object>[]));
      expect(await none.fetchHousehold(null), isNull);
      expect(await none.hasHousehold(), isFalse);
    });
  });

  group('화면', () {
    testWidgets('QR을 읽어 등록하고, 뒤로 가도 등록 화면으로 돌아오지 않는다', (tester) async {
      final repo = _FakeRepo();
      final container = _container(repo);
      final router = await pumpApp(
        tester,
        container,
        signedIn: true,
        location: Routes.registerQr,
      );
      await tap(tester, find.text('비추기'));
      // 카메라가 같은 QR을 거듭 읽어도 화면은 하나만 열린다
      expect(
        find.byType(HouseholdInfoScreen, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.text('anbu-009 QR을 읽었어요'), findsOneWidget);
      expect(find.textContaining('ABCDEFGH'), findsNothing);
      expect(_enabled(tester, '기기 등록하기'), isFalse);

      await tester.enterText(_field(0), ' 하계동 E ');
      await tester.enterText(_field(1), '보호자1');
      await tester.pump();
      await tap(tester, find.text('기기 등록하기'));

      expect(repo.calls, [
        'name 보호자1',
        'register anbu-009 ABCDEFGHJKLMNPQR 하계동 E',
      ]);
      expect(locationOf(router), Routes.registerWifi);
      expect(router.canPop(), isFalse);
      expect(find.textContaining('AnbuLight-anbu-009'), findsOneWidget);
      // 방금 등록한 가구를 보고, 등록 코드는 남기지 않는다
      expect(
        container.read(selectedHouseholdProvider),
        MockHomeRepository.checkingId,
      );
      expect(container.read(scannedDeviceProvider), isNull);
    });

    testWidgets('번호를 직접 넣어 등록하고, 이름을 비우면 이름은 보내지 않는다', (tester) async {
      final repo = _FakeRepo();
      await pumpApp(
        tester,
        _container(repo),
        signedIn: true,
        location: Routes.registerQr,
      );
      await tap(tester, find.text('번호 직접 입력'));
      await tester.enterText(_field(0), 'anbu-009');
      await tester.enterText(_field(2), '하계동 E');
      await tester.enterText(_field(1), 'abcd-efgh');
      await tester.pump();
      expect(_enabled(tester, '기기 등록하기'), isFalse);
      await tester.enterText(_field(1), 'abcd-efgh-jklm-npqr');
      await tester.pump();
      await tap(tester, find.text('기기 등록하기'));
      expect(repo.calls, ['register anbu-009 ABCDEFGHJKLMNPQR 하계동 E']);
    });

    testWidgets('기기 번호와 등록 코드는 키보드가 고치거나 기억하지 않는다', (tester) async {
      await pumpApp(
        tester,
        _container(_FakeRepo()),
        signedIn: true,
        location: Routes.registerInfo,
      );
      final fields = tester.widgetList<TextField>(find.byType(TextField));
      expect(fields.map((f) => f.autocorrect), [false, false, true, true]);
      expect(fields.map((f) => f.enableSuggestions), [
        false,
        false,
        true,
        true,
      ]);
      expect(fields.map((f) => f.enableIMEPersonalizedLearning), [
        false,
        false,
        true,
        true,
      ]);
      // 등록 코드는 글자 키보드로 받고 가리지 않는다
      expect(fields.elementAt(1).keyboardType, TextInputType.visiblePassword);
      expect(fields.elementAt(1).obscureText, isFalse);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('카메라 칸의 플래시 안내가 잘리지 않는다 (글자 $scale배)', (tester) async {
        await pumpApp(
          tester,
          ProviderContainer(),
          signedIn: true,
          location: Routes.registerQr,
          textScale: scale,
        );
        tester.view.physicalSize = const Size(320, 568);
        await tester.pumpAndSettle();
        final box = tester.getRect(find.byType(QrViewfinder));
        final text = tester.getRect(find.textContaining('플래시'));
        expect(text.left, greaterThan(box.left));
        expect(text.right, lessThan(box.right));
        expect(text.top, greaterThan(box.top));
      });
    }

    testWidgets('카메라를 열지 못하면 오류 글 위에 맞춤 칸과 플래시 안내를 두지 않는다', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: QrViewfinder(camera: Text('카메라 권한이 꺼져 있어요'), guide: false),
        ),
      );
      expect(find.text('카메라 권한이 꺼져 있어요'), findsOneWidget);
      expect(find.textContaining('플래시'), findsNothing);
    });

    testWidgets('푸시로 연 알림이 위에 있는 동안 카메라를 끄고, 돌아오면 다시 켠다', (tester) async {
      final router = await pumpApp(
        tester,
        _container(_FakeRepo()),
        signedIn: true,
        location: Routes.registerQr,
      );
      final camera = find.text('비추기', skipOffstage: false);
      expect(camera, findsOneWidget);
      unawaited(router.push(Routes.alertDetail('a-101')));
      await tester.pumpAndSettle();
      expect(camera, findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(camera, findsOneWidget);
    });

    testWidgets('다른 QR이면 알리고 그대로 있는다', (tester) async {
      await pumpApp(
        tester,
        _container(_FakeRepo(), code: 'https://example.com'),
        signedIn: true,
        location: Routes.registerQr,
      );
      await tap(tester, find.text('비추기'));
      expect(find.textContaining('안부등 QR 코드가 아니에요'), findsOneWidget);
      expect(find.byType(QrScanScreen), findsOneWidget);
    });

    testWidgets('실패하면 까닭을 알리고, 넣은 값을 둔 채 다시 누를 수 있다', (tester) async {
      final repo = _FakeRepo()
        ..error = const RegistrationException('등록 코드가 맞지 않아요');
      final router = await pumpApp(
        tester,
        _container(repo),
        signedIn: true,
        location: Routes.registerQr,
      );
      await tap(tester, find.text('비추기'));
      await tester.enterText(_field(0), '중계동 B');
      await tester.pump();
      await tap(tester, find.text('기기 등록하기'));
      expect(find.text('등록 코드가 맞지 않아요'), findsOneWidget);
      expect(find.text('중계동 B'), findsOneWidget);

      repo
        ..error = null
        ..hang = true;
      await closeMessage(tester);
      await tester.tap(find.text('기기 등록하기'));
      await tester.pump();
      expect(_enabled(tester, '등록하고 있어요'), isFalse);
      await tester.pump(serverTimeout + const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('인터넷 연결을 확인'), findsOneWidget);

      repo.hang = false;
      await closeMessage(tester);
      await tap(tester, find.text('기기 등록하기'));
      expect(locationOf(router), Routes.registerWifi);
    });

    testWidgets('등록하는 동안 연 알림을 바꾸지 않고, 돌아오면 와이파이로 간다', (tester) async {
      final repo = _FakeRepo()..registering = Completer<void>();
      final router = await pumpApp(
        tester,
        _container(repo),
        signedIn: true,
        location: Routes.registerQr,
      );
      await tap(tester, find.text('비추기'));
      await tester.enterText(_field(0), '중계동 B');
      await tester.pump();
      await tap(tester, find.text('기기 등록하기'));
      pushAlertDetail(router, 'a-101');
      await tester.pumpAndSettle();
      repo.registering!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.registerWifi);
    });

    testWidgets('서버를 읽지 못해도 와이파이 안내를 보이고, 버튼이 휴대폰 설정을 연다', (tester) async {
      final opened = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        systemSettingsChannel,
        (call) async {
          opened.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          systemSettingsChannel,
          null,
        ),
      );
      await pumpApp(
        tester,
        _container(_FakeRepo()..readFails = true),
        signedIn: true,
        location: Routes.registerWifi,
      );
      expect(find.textContaining('AnbuLight로 시작하는'), findsOneWidget);
      await tap(tester, find.text('와이파이 설정 열기'));
      expect(opened, ['wifi']);
    });

    testWidgets('첫 소식이 올 때까지 기다린다고 보이다가, 오면 마쳤다고 한다', (tester) async {
      final repo = _FakeRepo()
        // 5분 전에 시험으로 켰다 끄고 1분 전에 등록한 기기
        ..lastSeenAt = DateTime.now().subtract(const Duration(minutes: 5))
        ..installedAt = DateTime.now().subtract(const Duration(minutes: 1));
      await pumpApp(
        tester,
        _container(repo),
        signedIn: true,
        location: Routes.registerDone,
      );
      expect(find.text('기기 소식을 기다리고 있어요'), findsOneWidget);
      expect(find.textContaining('마쳤어요'), findsNothing);

      repo.lastSeenAt = DateTime.now();
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(find.text('하계동 E 등록을 마쳤어요'), findsOneWidget);
      // 휴대폰 알림이 꺼져 있으면 꺼졌다고 보인다 (개발용 알림 상태는 꺼짐)
      expect(find.text('알림 받기'), findsOneWidget);
      expect(find.text('꺼짐'), findsOneWidget);
    });

    testWidgets('이미 가구가 있으면 로그인 뒤 등록을 건너뛴다', (tester) async {
      final router = await pumpApp(
        tester,
        _container(_FakeRepo()..registered = true),
        signedIn: true,
        location: Routes.notifications,
      );
      await tap(tester, find.text('나중에 할게요'));
      expect(locationOf(router), Routes.home);
    });

    testWidgets('가구가 있는지 묻는 동안 다시 눌러도 등록 화면은 하나만 열린다', (tester) async {
      final repo = _FakeRepo()..household = Completer<bool>();
      await pumpApp(
        tester,
        _container(repo),
        signedIn: true,
        location: Routes.notifications,
      );
      await tap(tester, find.text('나중에 할게요'));
      await tap(tester, find.text('나중에 할게요'));
      repo.household!.complete(false);
      await tester.pumpAndSettle();
      expect(find.byType(QrScanScreen, skipOffstage: false), findsOneWidget);
    });

    testWidgets('연결된 가구가 없으면 홈에서 등록을 시작할 수 있다', (tester) async {
      final container = ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(_NoHome())],
      );
      await pumpApp(tester, container, signedIn: true, location: Routes.home);
      await tap(tester, find.text('기기 등록하기'));
      expect(find.byType(QrScanScreen), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final path in [
          Routes.registerQr,
          Routes.registerInfo,
          Routes.registerWifi,
          Routes.registerDone,
        ]) {
          for (final connected in [true, false]) {
            testWidgets('넘치지 않는다: $path ${size.width.toInt()} '
                '글자 $scale배 ${connected ? '연결' : '기다림'}', (tester) async {
              final container = ProviderContainer(
                overrides: [
                  registrationRepositoryProvider.overrideWithValue(
                    _FakeRepo()..lastSeenAt = connected ? DateTime.now() : null,
                  ),
                ],
              );
              await pumpApp(
                tester,
                container,
                signedIn: true,
                textScale: scale,
              );
              if (connected) {
                container.read(scannedDeviceProvider.notifier).set(_claim);
              }
              tester.view.physicalSize = size;
              await goTo(tester, container, path);
              expect(tester.takeException(), isNull);
            });
          }
        }
      }
    }
  });
}
