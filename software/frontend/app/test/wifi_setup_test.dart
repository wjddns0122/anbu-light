// A6 와이파이(F10): 앱이 기기에 직접 붙어 집 와이파이를 보낸다
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/theme/app_colors.dart';
import 'package:anbu_guardian/core/widgets/app_button.dart';
import 'package:anbu_guardian/core/widgets/form_fields.dart';
import 'package:anbu_guardian/features/device_registration/data/platform_device_wifi_client.dart';
import 'package:anbu_guardian/features/device_registration/domain/device_wifi_client.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_models.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_repository.dart';
import 'package:anbu_guardian/features/device_registration/presentation/registration_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';

class _Repo implements RegistrationRepository {
  @override
  Future<bool> hasHousehold() async => true;

  @override
  Future<void> updateName(String name) async {}

  @override
  Future<String> register(DeviceClaim claim, String alias) async => 'h1';

  @override
  Future<RegisteredHousehold?> fetchHousehold(String? id) async =>
      const RegisteredHousehold(
        householdId: 'h1',
        alias: '하계동 E',
        deviceId: 'anbu-009',
      );
}

class _Wifi implements DeviceWifiClient {
  final calls = <String>[];
  bool canJoin = true;
  bool joins = true;
  String deviceId = 'anbu-009';
  String? sendError;
  String? scanError;

  /// [status]가 차례로 주는 것. null이면 통신 실패. 마지막 값을 되풀이한다.
  List<DeviceWifiStatus?> statuses = const [
    DeviceWifiStatus(DeviceWifiState.trying),
    DeviceWifiStatus(DeviceWifiState.ok),
  ];
  int _asked = 0;

  @override
  Future<bool> supported() async => canJoin;

  @override
  Future<bool> join(String ssid) async {
    calls.add('join $ssid');
    return joins;
  }

  @override
  Future<DeviceInfo> info() async =>
      DeviceInfo(deviceId: deviceId, fw: '0.8.0');

  @override
  Future<NetworkScan> networks({bool rescan = false}) async {
    calls.add(rescan ? 'rescan' : 'networks');
    if (scanError case final code?) throw DeviceWifiException(code);
    return NetworkScan(
      scanning: rescan,
      networks: rescan
          ? const []
          : const [
              DeviceNetwork(ssid: '시험망', rssi: -50, open: false),
              DeviceNetwork(ssid: '열린망', rssi: -80, open: true),
            ],
    );
  }

  @override
  Future<void> send(String ssid, String password) async {
    calls.add('send $ssid/$password');
    if (sendError case final code?) throw DeviceWifiException(code);
  }

  @override
  Future<DeviceWifiStatus> status() async {
    final s = statuses[_asked < statuses.length ? _asked : statuses.length - 1];
    _asked++;
    return s ?? (throw const DeviceWifiException('io'));
  }

  @override
  Future<void> leave() async => calls.add('leave');
}

Future<GoRouter> _open(
  WidgetTester tester,
  _Wifi wifi, {
  String location = Routes.registerWifi,
  double textScale = 1,
  Size? size,
}) async {
  final container = ProviderContainer(
    overrides: [
      registrationRepositoryProvider.overrideWithValue(_Repo()),
      deviceWifiClientProvider.overrideWithValue(wifi),
    ],
  );
  final router = await pumpApp(
    tester,
    container,
    signedIn: true,
    textScale: textScale,
  );
  if (size != null) tester.view.physicalSize = size;
  await goTo(tester, container, location);
  return router;
}

/// 빙글빙글 표시가 있는 화면은 `pumpAndSettle`이 끝나지 않아 1초씩 넘긴다.
Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pumpAndSettle();
}

bool _enabled(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label)).onPressed !=
    null;

Future<void> _type(WidgetTester tester, int field, String text) async {
  await tester.enterText(find.byType(TextField).at(field), text);
  await tester.pump();
}

/// 누른 뒤 빙글빙글 표시를 기다리지 않는다.
Future<void> _press(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pump();
  await tester.tap(find.text(label));
  await tester.pump();
}

Future<void> _toPassword(WidgetTester tester) async {
  await tap(tester, find.text('기기와 연결하기'));
  await tap(tester, find.text('시험망'));
}

void main() {
  group('화면', () {
    testWidgets('붙지 못하면 다시 시도와 직접 연결을 보인다', (tester) async {
      final wifi = _Wifi()..joins = false;
      await _open(tester, wifi);
      await tap(tester, find.text('기기와 연결하기'));
      expect(wifi.calls, containsAllInOrder(['join AnbuLight-anbu-009']));
      expect(find.text('기기와 연결하지 못했어요'), findsOneWidget);
      expect(find.textContaining('보라색 불'), findsOneWidget);
      await tap(tester, find.text('다시 시도'));
      await tap(tester, find.text('직접 연결하기'));
      expect(find.text('와이파이 설정 열기'), findsOneWidget);
      expect(find.text('연결을 마쳤어요'), findsOneWidget);
    });

    testWidgets('등록한 기기가 아니면 떨어지고 알린다', (tester) async {
      final wifi = _Wifi()..deviceId = 'anbu-001';
      await _open(tester, wifi);
      await tap(tester, find.text('기기와 연결하기'));
      expect(find.text('등록한 기기가 아니에요'), findsOneWidget);
      expect(wifi.calls.last, 'leave');
      expect(wifi.calls, isNot(contains('networks')));
    });

    testWidgets('목록을 보이고, 비밀번호 없는 망은 입력칸을 숨긴다', (tester) async {
      final wifi = _Wifi();
      await _open(tester, wifi);
      await tap(tester, find.text('기기와 연결하기'));
      expect(find.text('시험망'), findsOneWidget);
      expect(find.text('신호 약함 · 비밀번호 없음'), findsOneWidget);
      expect(find.text('신호 강함 · 비밀번호 있음'), findsOneWidget);
      await tap(tester, find.text('열린망'));
      expect(find.byType(TextField), findsNothing);
      expect(_enabled(tester, '연결하기'), isTrue);
      await _press(tester, '연결하기');
      await _wait(tester, 3);
      expect(wifi.calls, contains('send 열린망/'));
      expect(find.text('연결됐어요'), findsOneWidget);
    });

    testWidgets('새로 고침은 다 찾을 때까지 다시 묻는다', (tester) async {
      final wifi = _Wifi();
      await _open(tester, wifi);
      await tap(tester, find.text('기기와 연결하기'));
      await _press(tester, '목록 새로 고침');
      expect(find.text('와이파이를 찾고 있어요'), findsOneWidget);
      await _wait(tester, 3);
      expect(wifi.calls.sublist(wifi.calls.length - 2), ['rescan', 'networks']);
      expect(find.text('와이파이를 찾고 있어요'), findsNothing);
    });

    testWidgets('목록을 받는 중에 떨어졌으면 다시 붙게 한다', (tester) async {
      final wifi = _Wifi()..scanError = 'not_joined';
      await _open(tester, wifi);
      await _press(tester, '기기와 연결하기');
      await _wait(tester, 4);
      expect(find.text('다시 시도'), findsOneWidget);
      expect(wifi.calls.last, 'leave');
    });

    testWidgets('비밀번호는 8~63자여야 보낼 수 있고 가려진다', (tester) async {
      await _open(tester, _Wifi());
      await _toPassword(tester);
      TextField field() => tester.widget(find.byType(TextField));
      expect(field().obscureText, isTrue);
      expect(field().autocorrect, isFalse);
      expect(field().enableSuggestions, isFalse);
      for (final (length, ok) in [(0, false), (7, false), (8, true)]) {
        await _type(tester, 0, 'a' * length);
        expect(_enabled(tester, '연결하기'), ok, reason: '$length');
      }
      await _type(tester, 0, 'a' * 64);
      expect(_enabled(tester, '연결하기'), isFalse);
      await tap(tester, find.byTooltip('비밀번호 보기'));
      expect(field().obscureText, isFalse);
      await tap(tester, find.byTooltip('비밀번호 숨기기'));
      expect(field().obscureText, isTrue);
    });

    testWidgets('목록에 없으면 이름을 직접 넣는다', (tester) async {
      final wifi = _Wifi();
      await _open(tester, wifi);
      await tap(tester, find.text('기기와 연결하기'));
      await tap(tester, find.text('목록에 없어요 (이름 직접 입력)'));
      expect(_enabled(tester, '연결하기'), isFalse);
      await _type(tester, 0, '가' * 11); // 33바이트
      expect(_enabled(tester, '연결하기'), isFalse);
      await _type(tester, 0, '숨은망');
      expect(_enabled(tester, '연결하기'), isTrue);
      await _press(tester, '연결하기');
      await _wait(tester, 3);
      expect(wifi.calls, contains('send 숨은망/'));
    });

    testWidgets('연결되면 떨어지고 다음 화면으로 간다', (tester) async {
      final wifi = _Wifi();
      await _open(tester, wifi);
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      expect(find.text('집 와이파이에 연결하는 중이에요'), findsOneWidget);
      await _wait(tester, 3);
      expect(wifi.calls, contains('send 시험망/test-password'));
      expect(wifi.calls.last, 'leave');
      await tap(tester, find.text('계속하기'));
      expect(find.text('계속하기'), findsNothing);
      expect(find.text('2.4GHz', skipOffstage: false), findsNothing);
      expect(find.text('기기 등록'), findsOneWidget);
      expect(find.text('4/4'), findsOneWidget);
    });

    testWidgets('설정에서 열었으면 설정으로 돌아간다', (tester) async {
      final wifi = _Wifi();
      final router = await _open(tester, wifi, location: Routes.settings);
      router.push(Routes.settingsWifi);
      await tester.pumpAndSettle();
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      await _wait(tester, 3);
      await tap(tester, find.text('계속하기'));
      expect(find.text('와이파이 다시 설정'), findsNothing);
      expect(wifi.calls.last, 'leave');
    });

    for (final (reason, text) in [
      (15, '비밀번호가 맞지 않아요'),
      (202, '비밀번호가 맞지 않아요'),
      (201, '공유기 가까이'),
      (8, '연결하지 못했어요'),
    ]) {
      testWidgets('실패 $reason: 까닭을 알리고 이름을 둔 채 다시 받는다', (tester) async {
        final wifi = _Wifi()
          ..statuses = [DeviceWifiStatus(DeviceWifiState.fail, reason)];
        await _open(tester, wifi);
        await _toPassword(tester);
        await _type(tester, 0, 'test-password');
        await _press(tester, '연결하기');
        await _wait(tester, 2);
        expect(find.textContaining(text), findsOneWidget);
        expect(find.text('시험망'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          '',
        );
        expect(wifi.calls, isNot(contains('leave')));
      });
    }

    testWidgets('A6: 기기와 연결됐다고 보이고, 고른 이름은 고칠 수 없게 보인다', (tester) async {
      await _open(tester, _Wifi());
      await tap(tester, find.text('기기와 연결하기'));
      expect(find.text('anbu-009 기기와 연결됐어요'), findsOneWidget);
      expect(find.textContaining('기기가 찾은 것만 보여요'), findsOneWidget);
      await tap(tester, find.text('시험망'));
      expect(find.text('비밀번호를 넣어 주세요'), findsOneWidget);
      expect(find.byType(ReadOnlyField), findsOneWidget);
      expect(find.text('기기가 찾은 와이파이예요'), findsOneWidget);
      // 다른 와이파이를 고르러 돌아간다
      await tap(tester, find.text('다른 와이파이 고르기'));
      expect(find.text('집 와이파이를 골라 주세요'), findsOneWidget);
    });

    testWidgets('A6-2: 비밀번호가 틀리면 칸을 빨갛게 하고 까닭을 카드로 보인다', (tester) async {
      final wifi = _Wifi()
        ..statuses = [const DeviceWifiStatus(DeviceWifiState.fail, 15)];
      await _open(tester, wifi);
      await _toPassword(tester);
      OutlineInputBorder border() =>
          tester.widget<TextField>(find.byType(TextField)).decoration!
                  .enabledBorder!
              as OutlineInputBorder;
      expect(border().borderSide.color, isNot(AppColors.red700));
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      await _wait(tester, 2);
      expect(find.text('비밀번호가 맞지 않아요'), findsOneWidget);
      expect(find.text('다시 넣어 주세요. 와이파이 이름은 그대로 둘게요.'), findsOneWidget);
      expect(border().borderSide.color, AppColors.red700);
    });

    testWidgets('비밀번호 탓이 아니면 까닭을 입력칸 위에 보인다', (tester) async {
      final wifi = _Wifi()
        ..statuses = [const DeviceWifiStatus(DeviceWifiState.fail, 201)];
      await _open(tester, wifi);
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      await _wait(tester, 2);
      expect(
        tester.getRect(find.text('와이파이를 찾지 못했어요')).bottom,
        lessThan(tester.getRect(find.text('와이파이 이름')).top),
      );
    });

    testWidgets('비밀번호 없는 와이파이면 비밀번호를 넣으라고 하지 않는다', (tester) async {
      await _open(tester, _Wifi());
      await _press(tester, '기기와 연결하기');
      await tap(tester, find.text('열린망'));
      expect(find.text('이 와이파이에 연결할까요?'), findsOneWidget);
      expect(find.text('비밀번호를 넣어 주세요'), findsNothing);
    });

    testWidgets('기기가 바쁘면 알린다', (tester) async {
      await _open(tester, _Wifi()..sendError = 'busy');
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await tap(tester, find.text('연결하기'));
      expect(find.textContaining('잠시 뒤 다시 보내'), findsOneWidget);
    });

    testWidgets('잠깐 끊겼다 이어지면 그대로 기다린다', (tester) async {
      final wifi = _Wifi()
        ..statuses = const [null, null, DeviceWifiStatus(DeviceWifiState.ok)];
      await _open(tester, wifi);
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      await _wait(tester, 4);
      expect(find.text('연결됐어요'), findsOneWidget);
    });

    for (final (name, status, seconds) in [
      ('묻기에 계속 실패하면', null, 6),
      ('30초가 지나면', const DeviceWifiStatus(DeviceWifiState.trying), 31),
    ]) {
      testWidgets('$name 불을 확인하라고 한다', (tester) async {
        final wifi = _Wifi()..statuses = [status];
        await _open(tester, wifi);
        await _toPassword(tester);
        await _type(tester, 0, 'test-password');
        await _press(tester, '연결하기');
        await _wait(tester, seconds);
        expect(find.text('기기와 연결이 끊겼어요'), findsOneWidget);
        expect(find.text('연결을 마쳤어요'), findsOneWidget);
        expect(wifi.calls.last, 'leave');
        await tap(tester, find.text('다시 시도'));
        expect(find.text('시험망'), findsOneWidget);
      });
    }

    testWidgets('기다리다 화면을 닫으면 떨어지고 더 묻지 않는다', (tester) async {
      final wifi = _Wifi()
        ..statuses = const [DeviceWifiStatus(DeviceWifiState.trying)];
      final router = await _open(tester, wifi);
      await _toPassword(tester);
      await _type(tester, 0, 'test-password');
      await _press(tester, '연결하기');
      router.go(Routes.settings);
      await _wait(tester, 2);
      await _wait(tester, 1);
      expect(wifi.calls.last, 'leave');
      final asked = wifi._asked;
      await _wait(tester, 3);
      expect(wifi._asked, asked);
    });

    testWidgets('Android 10 미만은 직접 연결 안내를 보인다', (tester) async {
      await _open(tester, _Wifi()..canJoin = false);
      expect(find.text('기기와 연결하기'), findsNothing);
      expect(find.textContaining('AnbuLight-anbu-009'), findsOneWidget);
      expect(find.text('와이파이 설정 열기'), findsOneWidget);
    });
  });

  group('넘치지 않는다', () {
    final states = <String, (void Function(_Wifi), List<String>)>{
      '안내': ((_) {}, []),
      '직접': ((w) => w.canJoin = false, []),
      '못 붙음': ((w) => w.joins = false, ['기기와 연결하기']),
      '다른 기기': ((w) => w.deviceId = 'anbu-001', ['기기와 연결하기']),
      '목록': ((_) {}, ['기기와 연결하기']),
      '비밀번호': ((_) {}, ['기기와 연결하기', '시험망']),
      '직접 이름': ((_) {}, ['기기와 연결하기', '목록에 없어요 (이름 직접 입력)']),
      '완료': ((_) {}, ['기기와 연결하기', '열린망', '연결하기']),
      '끊김': ((w) => w.sendError = 'io', ['기기와 연결하기', '열린망', '연결하기']),
    };
    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final MapEntry(key: name, value: (setUp, taps))
            in states.entries) {
          testWidgets('$name ${size.width.toInt()} 글자 $scale배', (tester) async {
            final wifi = _Wifi();
            setUp(wifi);
            await _open(tester, wifi, textScale: scale, size: size);
            for (final label in taps) {
              await _press(tester, label);
              await _wait(tester, label == '연결하기' ? 3 : 1);
            }
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  group('기기 API', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    final sent = <Map<Object?, Object?>>[];

    void answer(Object? Function(MethodCall) respond) {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      sent.clear();
      messenger.setMockMethodCallHandler(deviceWifiChannel, (call) async {
        sent.add(call.arguments as Map<Object?, Object?>);
        return respond(call);
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(deviceWifiChannel, null),
      );
    }

    const client = PlatformDeviceWifiClient();

    test('보낼 값은 폼으로 감싼다', () async {
      answer((_) => {'status': 202, 'body': '{"state":"trying"}'});
      await client.send('우리 집&=', 'p+w %&rd');
      expect(sent.single['method'], 'POST');
      expect(sent.single['path'], '/api/wifi');
      expect(Uri.splitQueryString(sent.single['body'] as String), {
        'ssid': '우리 집&=',
        'pass': 'p+w %&rd',
      });
    });

    test('목록과 상태를 읽는다', () async {
      answer(
        (_) => {
          'status': 200,
          'body': '{"scanning":false,"networks":[{"ssid":"a","rssi":-52,"open":true}]}',
        },
      );
      final scan = await client.networks(rescan: true);
      expect(sent.single['path'], '/api/networks?rescan=1');
      expect((scan.scanning, scan.networks.single.rssi), (false, -52));

      answer((_) => {'status': 200, 'body': '{"state":"fail","reason":201}'});
      final status = await client.status();
      expect((status.state, status.reason), (DeviceWifiState.fail, 201));
    });

    test('거절, 통신 실패, 이상한 응답을 구분한다', () async {
      Future<void> expectCode(String code) => expectLater(
        client.status(),
        throwsA(isA<DeviceWifiException>().having((e) => e.code, 'code', code)),
      );
      answer((_) => {'status': 409, 'body': '{"error":"busy"}'});
      await expectCode('busy');
      answer((_) => throw PlatformException(code: 'io'));
      await expectCode('io');
      answer((_) => {'status': 200, 'body': '<html>'});
      await expectCode('bad_response');
    });
  });
}
