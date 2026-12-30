// 어르신께 전화(F4), 설정(C5)·내 정보, 알림 상태(F5), 방문 결과(F4)
import 'dart:async';
import 'dart:convert';

import 'package:anbu_guardian/core/platform/app_version.dart';
import 'package:anbu_guardian/core/platform/system_settings.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/widgets/badges.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/data/supabase_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/calls/data/elder_phone_stores.dart';
import 'package:anbu_guardian/features/calls/domain/elder_phone.dart';
import 'package:anbu_guardian/features/calls/presentation/call_elder.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/onboarding/data/device_notification_setup_repository.dart';
import 'package:anbu_guardian/features/onboarding/domain/notification_setup_models.dart';
import 'package:anbu_guardian/features/onboarding/domain/notification_setup_repository.dart';
import 'package:anbu_guardian/features/onboarding/presentation/onboarding_providers.dart';
import 'package:anbu_guardian/features/push/data/noop_push.dart';
import 'package:anbu_guardian/features/push/presentation/push_providers.dart';
import 'package:anbu_guardian/features/settings/data/mock_settings_repository.dart';
import 'package:anbu_guardian/features/settings/data/supabase_settings_repository.dart';
import 'package:anbu_guardian/features/settings/domain/settings_models.dart';
import 'package:anbu_guardian/features/settings/domain/settings_repository.dart';
import 'package:anbu_guardian/features/settings/presentation/settings_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

const _launcher = MethodChannel('plugins.flutter.io/url_launcher');

/// 전화 앱에 넘긴 주소를 모은다
List<String> _calls(WidgetTester tester) {
  final urls = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_launcher, (call) async {
    if (call.method == 'launch') {
      urls.add((call.arguments as Map)['url'] as String);
    }
    return true;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(_launcher, null));
  return urls;
}

/// 휴대폰 설정 채널. 연 화면을 모은다.
List<String> _settingsPages(WidgetTester tester) {
  final pages = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(systemSettingsChannel, (call) async {
    pages.add(call.method);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(systemSettingsChannel, null),
  );
  return pages;
}

class _Settings extends MockSettingsRepository {
  Object? nameError;
  Object? phoneError;
  Object? readError;
  final calls = <String>[];
  Map<String, String> aliases = {};

  @override
  Future<Map<String, String>> fetchHouseholdAliases() async => aliases;

  @override
  Future<MyProfile> fetchProfile() async {
    if (readError case final e?) throw e;
    return super.fetchProfile();
  }

  @override
  Future<void> updateName(String name) async {
    calls.add('name:$name');
    if (nameError case final e?) throw e;
    await super.updateName(name);
  }

  @override
  Future<void> updatePhone(String? phone) async {
    calls.add('phone:$phone');
    if (phoneError case final e?) throw e;
    await super.updatePhone(phone);
  }
}

class _FailingStore extends MemoryElderPhoneStore {
  @override
  Future<void> write(String householdId, String? phone) =>
      throw Exception('disk');
}

class _Home extends MockHomeRepository {
  const _Home(this.error);

  final Object error;

  @override
  Future<HomeState> fetchHome(String? householdId) async => throw error;
}

class _Notifications implements NotificationSetupRepository {
  NotificationStatus status = const NotificationStatus(
    allowed: false,
    channelOn: true,
    batteryExempt: false,
  );

  @override
  Future<NotificationStatus> fetchStatus() async => status;
}

/// 처음에는 읽고, [error]를 넣으면 다시 읽지 못한다
class _FlakyHome extends MockHomeRepository {
  _FlakyHome([this.state]);

  final HomeState? state;
  Object? error;

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    if (error case final e?) throw e;
    return state ?? await super.fetchHome(householdId);
  }
}

class _Push extends NoopPushMessaging {
  _Push({this.allows = false, this.shows = false});

  final bool allows;
  final bool shows;
  final opened = StreamController<String>.broadcast();

  @override
  Stream<String> get openedAlertIds => opened.stream;

  @override
  Future<bool> requestPermission() async => allows;

  @override
  Future<bool> showTest() async => shows;
}

void _resume(WidgetTester tester) {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

SupabaseClient _client(
  List<http.Request> sent,
  (Object?, int) Function(http.Request) respond,
) => SupabaseClient(
  'https://example.supabase.co',
  'sb_publishable_test',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
  httpClient: MockClient((r) async {
    sent.add(r);
    final (body, status) = respond(r);
    return http.Response(
      jsonEncode(body),
      status,
      request: r,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

void main() {
  test('전화번호를 서버와 같은 규칙으로 다듬는다', () {
    for (final (input, digits) in [
      ('010-0000-0000', '01000000000'),
      (' 02 000 0000 ', '020000000'),
      ('+82 10-0000-0000', '01000000000'),
      ('+82 010-0000-0000', '01000000000'),
      ('119', null),
      ('10-0000-0000', null),
      ('010-0000-00000', null),
      ('', null),
      ('없음', null),
    ]) {
      expect(normalizePhone(input), digits, reason: input);
    }
    expect(formatPhone('01000000000'), '010-0000-0000');
    expect(formatPhone('020000000'), '02-000-0000');
    expect(formatPhone('0200000000'), '02-0000-0000');
    expect(formatPhone('0310000000'), '031-000-0000');
  });

  group('어르신께 전화', () {
    testWidgets('번호가 없으면 받아서 저장하고 걸고, 다음에는 바로 건다', (tester) async {
      final urls = _calls(tester);
      final store = MemoryElderPhoneStore();
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [elderPhoneStoreProvider.overrideWithValue(store)],
        ),
        signedIn: true,
      );
      await tap(tester, find.text('전화 걸기'));
      expect(urls, isEmpty);
      expect(find.textContaining('서버로 보내지 않아요'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '1234');
      await tap(tester, find.text('저장하고 전화 걸기'));
      expect(find.textContaining('전화번호를 확인'), findsOneWidget);
      expect(store.phones, isEmpty);

      await tester.enterText(find.byType(TextField), '010-0000-0000');
      await tap(tester, find.text('저장하고 전화 걸기'));
      expect(urls, ['tel:01000000000']);
      expect(store.phones, {MockHomeRepository.normalId: '01000000000'});

      await tap(tester, find.text('전화 걸기'));
      expect(urls, hasLength(2));
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('전화 앱을 열지 못하면 번호를 알려 준다', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(_launcher, (_) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(_launcher, null));
      final store = MemoryElderPhoneStore();
      await store.write(MockHomeRepository.normalId, '01000000000');
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [elderPhoneStoreProvider.overrideWithValue(store)],
        ),
        signedIn: true,
      );
      await tap(tester, find.text('전화 걸기'));
      expect(find.textContaining('01000000000에 직접 전화해'), findsOneWidget);
    });

    testWidgets('번호를 넣는 동안 누른 푸시의 알림이 가려지지 않는다', (tester) async {
      final push = _Push();
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [pushMessagingProvider.overrideWithValue(push)],
        ),
        signedIn: true,
      );
      await tap(tester, find.text('전화 걸기'));
      expect(find.byType(TextField), findsOneWidget);
      push.opened.add(MockAlertRepository.emergencyId);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.text('119에 전화하기'), findsOneWidget);
    });

    testWidgets('번호를 넣는 동안 홈이 바뀌어도 전화를 건다', (tester) async {
      final urls = _calls(tester);
      final container = ProviderContainer();
      await pumpApp(tester, container, signedIn: true);
      await tap(tester, find.text('전화 걸기'));
      container
          .read(selectedHouseholdProvider.notifier)
          .select(MockHomeRepository.emergencyId);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '010-0000-0000');
      await tap(tester, find.text('저장하고 전화 걸기'));
      expect(urls, ['tel:01000000000']);
    });

    testWidgets('아래쪽 버튼 줄이 있는 폰에서 시트 버튼이 가리지 않는다', (tester) async {
      await pumpApp(tester, ProviderContainer(), signedIn: true);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await tester.pumpAndSettle();
      await tap(tester, find.text('전화 걸기'));
      expect(
        tester.getRect(find.text('저장하고 전화 걸기')).bottom,
        lessThan(800 - 48),
      );
    });

    testWidgets('시트를 닫으면 걸지 않고, 저장하지 못하면 알린다', (tester) async {
      final urls = _calls(tester);
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [
            elderPhoneStoreProvider.overrideWithValue(_FailingStore()),
          ],
        ),
        signedIn: true,
      );
      await tap(tester, find.text('전화 걸기'));
      await tester.enterText(find.byType(TextField), '010-0000-0000');
      await tap(tester, find.text('저장하고 전화 걸기'));
      expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(urls, isEmpty);
    });

    for (final (name, location, household, label) in [
      ('확인 중 홈', Routes.home, MockHomeRepository.checkingId, '전화 걸기'),
      ('끊김 홈', Routes.home, MockHomeRepository.offlineId, '전화'),
      ('알림 목록', Routes.alerts, null, '전화'),
      (
        '대답 없음',
        Routes.alertDetail(MockAlertRepository.noResponseId),
        null,
        '전화 걸기',
      ),
      (
        '비상',
        Routes.alertDetail(MockAlertRepository.emergencyId),
        null,
        '어르신께 전화',
      ),
    ]) {
      testWidgets('$name에서도 건다', (tester) async {
        _calls(tester);
        final container = ProviderContainer();
        await pumpApp(tester, container, signedIn: true);
        if (household != null) {
          container.read(selectedHouseholdProvider.notifier).select(household);
        }
        await goTo(tester, container, location);
        await tap(tester, find.text(label));
        expect(find.text('저장하고 전화 걸기'), findsOneWidget);
      });
    }

    for (final size in const [Size(360, 640), Size(320, 568)]) {
      testWidgets('자판이 올라온 작은 폰에서 글자 2배여도 넘치지 않는다 ${size.width}', (
        tester,
      ) async {
        await pumpApp(
          tester,
          ProviderContainer(),
          signedIn: true,
          textScale: 2,
        );
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await tap(tester, find.text('전화 걸기'));
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tap(tester, find.text('저장하고 전화 걸기'));
        expect(find.textContaining('전화번호를 확인'), findsOneWidget);
      });
    }
  });

  group('설정', () {
    late _Settings settings;
    late _Notifications notifications;
    late MemoryElderPhoneStore phones;

    setUp(() {
      settings = _Settings();
      notifications = _Notifications();
      phones = MemoryElderPhoneStore();
    });

    ProviderContainer container({Object? homeError}) => ProviderContainer(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(settings),
        notificationSetupRepositoryProvider.overrideWithValue(notifications),
        elderPhoneStoreProvider.overrideWithValue(phones),
        if (homeError != null)
          homeRepositoryProvider.overrideWithValue(_Home(homeError)),
      ],
    );

    testWidgets('어르신 전화번호를 바꾸고 지운다', (tester) async {
      phones.phones[MockHomeRepository.normalId] = '01000000000';
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('나 포함 2명'), findsOneWidget);
      expect(find.text('저장됨'), findsOneWidget);
      await tap(tester, find.text('어르신 전화번호'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '010-0000-0000',
      );
      await tester.enterText(find.byType(TextField), '02-000-0000');
      await tap(tester, find.text('저장하기'));
      expect(phones.phones.values, ['020000000']);

      await tap(tester, find.text('어르신 전화번호'));
      await tap(tester, find.text('번호 지우기'));
      expect(phones.phones, isEmpty);
      expect(find.text('없음'), findsOneWidget);
    });

    testWidgets('여러 집을 맡으면 홈에 보이지 않는 집의 번호도 바꾼다', (tester) async {
      settings.aliases = {MockHomeRepository.normalId: '하계동 E', 'h9': '월계동 C'};
      phones.phones['h9'] = '01000000000';
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('어르신 전화번호'), findsNWidgets(2));
      await tap(tester, find.text('월계동 C').first); // 아래는 생활 시간 줄
      await tester.enterText(find.byType(TextField), '02-000-0000');
      await tap(tester, find.text('저장하기'));
      expect(phones.phones, {'h9': '020000000'});
    });

    testWidgets('알림이 꺼져 있으면 꺼짐, 휴대폰 설정에서 켜고 오면 켜짐', (tester) async {
      final pages = _settingsPages(tester);
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('꺼짐'), findsOneWidget);
      await tap(tester, find.text('알림 받기'));
      expect(find.text('시험 알림 보내기'), findsOneWidget);
      expect(find.text('나중에 할게요'), findsNothing);
      await tap(tester, find.text('휴대폰 알림 설정 열기'));
      expect(pages, ['notifications']);
      await tap(tester, find.byTooltip('뒤로'));

      notifications.status = const NotificationStatus(
        allowed: true,
        channelOn: true,
        batteryExempt: false,
      );
      _resume(tester);
      await tester.pumpAndSettle();
      expect(find.text('켜짐'), findsOneWidget);

      // 앱 알림은 켜고 "어르신 알림"만 껐을 때
      notifications.status = const NotificationStatus(
        allowed: true,
        channelOn: false,
        batteryExempt: true,
      );
      _resume(tester);
      await tester.pumpAndSettle();
      expect(find.text('꺼짐'), findsOneWidget);
    });

    testWidgets('새로 읽지 못하면 옛 "정상"을 보이지 않는다', (tester) async {
      final home = _FlakyHome();
      final c = ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(home)],
      );
      await pumpApp(tester, c, signedIn: true, location: Routes.settings);
      expect(find.text('정상'), findsOneWidget);
      expect(find.text('10:05 기준'), findsOneWidget);
      home.error = Exception('offline');
      c.invalidate(homeStateProvider);
      await tester.pumpAndSettle();
      expect(find.text('정상'), findsNothing);
      expect(find.text('새로 불러오지 못했어요'), findsOneWidget);
    });

    testWidgets('소식을 받은 적 없는 기기를 "연결 끊김"이라고 하지 않는다', (tester) async {
      for (final everSeen in [true, false]) {
        final state = OfflineHome(
          householdId: 'h1',
          alias: '월계동 C',
          deviceLabel: 'anbu-003',
          offlineLabel: '',
          offlineFraction: 0,
          sinceText: '',
          note: '',
          escalation: const [],
          checklist: const [],
          lastRecord: const LastRecord(timeLabel: '', envText: ''),
          everSeen: everSeen,
        );
        await tester.pumpWidget(const SizedBox());
        await pumpApp(
          tester,
          ProviderContainer(
            overrides: [
              homeRepositoryProvider.overrideWithValue(_FlakyHome(state)),
            ],
          ),
          signedIn: true,
          location: Routes.settings,
        );
        expect(find.text('월계동 C'), findsOneWidget);
        expect(
          find.byType(StatusBadge),
          everSeen ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('저장도 다시 읽기도 실패하면 쓴 글과 까닭이 남는다', (tester) async {
      final c = container();
      await pumpApp(
        tester,
        c,
        signedIn: true,
        location: Routes.settingsProfile,
      );
      await tester.enterText(find.byType(TextField).first, '큰딸');
      settings
        ..nameError = Exception('offline')
        ..readError = Exception('offline');
      await tap(tester, find.text('저장하기'));
      expect(find.text('큰딸'), findsOneWidget);
      expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      settings.readError = null;
      c.invalidate(myProfileProvider);
      await tester.pumpAndSettle();
      expect(find.text('큰딸'), findsOneWidget);
    });

    testWidgets('서버를 읽지 못해도 로그아웃할 수 있다', (tester) async {
      settings.readError = Exception('offline');
      final c = container(homeError: Exception('offline'));
      final router = await pumpApp(
        tester,
        c,
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('불러오지 못했어요'), findsOneWidget);
      expect(find.text('가구를 불러오지 못했어요'), findsOneWidget);
      await tap(tester, find.text('로그아웃'));
      expect(c.read(authSessionProvider), isFalse);
      expect(locationOf(router), Routes.login);
    });

    testWidgets('내 정보를 읽지 못했어도 1분 뒤 다시 읽는다', (tester) async {
      settings.readError = Exception('offline');
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('불러오지 못했어요'), findsOneWidget);
      settings.readError = null;
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('보호자5'), findsOneWidget);
    });

    testWidgets('가구가 없으면 기기 등록을 권한다', (tester) async {
      await pumpApp(
        tester,
        container(homeError: const NoHouseholdException()),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('기기 등록하기'), findsOneWidget);
      expect(find.text('어르신 전화번호'), findsNothing);
    });

    testWidgets('깔린 앱의 버전을 보이고, 읽지 못하면 줄을 두지 않는다', (tester) async {
      Future<void> open() => pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(
        () => messenger.setMockMethodCallHandler(appInfoChannel, null),
      );
      messenger.setMockMethodCallHandler(
        appInfoChannel,
        (_) async => throw PlatformException(code: 'error'),
      );
      await open();
      expect(find.text('개인정보 · 수집 항목'), findsOneWidget);
      expect(find.text('앱 버전'), findsNothing);
      final read = ProviderScope.containerOf(
        tester.element(find.text('개인정보 · 수집 항목')),
      ).read(appVersionProvider);
      expect((read.hasValue, read.value), (true, null));

      await tester.pumpWidget(const SizedBox());
      messenger.setMockMethodCallHandler(
        appInfoChannel,
        (call) async => call.method == 'version' ? '0.1.0-3c39801' : null,
      );
      await open();
      expect(find.text('앱 버전'), findsOneWidget);
      expect(find.text('0.1.0-3c39801'), findsOneWidget);
    });

    testWidgets('개인정보 · 수집 항목을 열어 끝까지 읽고 설정으로 돌아온다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      await tap(tester, find.text('개인정보 · 수집 항목'));
      expect(locationOf(router), Routes.settingsPrivacy);
      expect(find.text('어르신 댁 기기가 모으는 것'), findsOneWidget);
      await tester.ensureVisible(find.text('얼마나 보관하나요'));
      await tester.pumpAndSettle();
      expect(find.text('보관 기간은 아직 정하지 않았어요'), findsOneWidget);
      await tap(tester, find.byTooltip('뒤로'));
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('이름과 연락처를 저장하면 설정에 바로 보인다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      await tap(tester, find.text('보호자5'));
      expect(locationOf(router), Routes.settingsProfile);
      await tester.enterText(find.byType(TextField).first, ' 큰딸 ');
      await tester.enterText(find.byType(TextField).last, '010-0000-0000');
      await tap(tester, find.text('저장하기'));
      expect(settings.calls, ['name:큰딸', 'phone:01000000000']);
      expect(locationOf(router), Routes.settings);
      expect(find.text('큰딸'), findsOneWidget);
    });

    testWidgets('바꾼 것만 보내고, 연락처를 비우면 지운다', (tester) async {
      await settings.updatePhone('01000000000');
      settings.calls.clear();
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsProfile,
      );
      await tester.enterText(find.byType(TextField).last, '');
      await tap(tester, find.text('저장하기'));
      expect(settings.calls, ['phone:null']);
    });

    testWidgets('틀린 번호는 보내지 않고, 저장에 실패하면 남아서 다시 누를 수 있다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsProfile,
      );
      await tester.enterText(find.byType(TextField).first, '큰딸');
      await tester.enterText(find.byType(TextField).last, '1234');
      await tap(tester, find.text('저장하기'));
      expect(settings.calls, isEmpty);
      expect(find.textContaining('전화번호를 확인'), findsOneWidget);

      settings.phoneError = const SettingsException('보호자만 연락처를 넣을 수 있어요.');
      await tester.enterText(find.byType(TextField).last, '010-0000-0000');
      await tap(tester, find.text('저장하기'));
      expect(find.textContaining('보호자만'), findsOneWidget);
      expect(find.text('큰딸'), findsOneWidget);
      expect(locationOf(router), Routes.settingsProfile);

      // 이름은 이미 저장됐으므로 연락처만 다시 보낸다
      settings
        ..phoneError = null
        ..calls.clear();
      await tap(tester, find.text('저장하기'));
      expect(settings.calls, ['phone:01000000000']);
      expect(locationOf(router), Routes.settings);
    });
  });

  group('알림 받기 (A3)', () {
    Future<List<String>> open(
      WidgetTester tester,
      _Push push, [
      _Notifications? status,
    ]) async {
      final pages = _settingsPages(tester);
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [
            pushMessagingProvider.overrideWithValue(push),
            notificationSetupRepositoryProvider.overrideWithValue(
              status ?? _Notifications(),
            ),
          ],
        ),
        signedIn: true,
        location: Routes.notifications,
      );
      return pages;
    }

    testWidgets('허용하면 켜짐으로 바뀐다', (tester) async {
      final status = _Notifications();
      final pages = await open(tester, _Push(allows: true), status);
      status.status = const NotificationStatus(
        allowed: true,
        channelOn: true,
        batteryExempt: false,
      );
      await tap(tester, find.text('허용'));
      expect(find.text('허용'), findsNothing);
      expect(find.text('켜짐'), findsNWidgets(2));
      expect(pages, isEmpty);
    });

    testWidgets('다시 묻지 않는 폰이면 휴대폰 설정을 열고, 배터리 설정도 연다', (tester) async {
      final pages = await open(tester, _Push());
      await tap(tester, find.text('허용'));
      await tap(tester, find.text('설정 열기'));
      expect(pages, ['notifications', 'battery']);
    });

    testWidgets('한 번만 거절했으면 휴대폰 설정으로 보내지 않는다', (tester) async {
      final status = _Notifications()
        ..status = const NotificationStatus(
          allowed: false,
          channelOn: true,
          batteryExempt: false,
          canAskAgain: true,
        );
      final pages = await open(tester, _Push(), status);
      await tap(tester, find.text('허용'));
      expect(pages, isEmpty);
      expect(find.text('허용'), findsOneWidget);
    });

    testWidgets('"어르신 알림"만 꺼져 있으면 그것을 켜라고 한다', (tester) async {
      final status = _Notifications()
        ..status = const NotificationStatus(
          allowed: true,
          channelOn: false,
          batteryExempt: true,
        );
      await open(tester, _Push(), status);
      await tap(tester, find.text('시험 알림 보내기'));
      expect(find.textContaining('"중요 알림 소리"를 먼저'), findsOneWidget);
      // 켜라고 한 이름의 줄이 화면에 있다
      expect(find.text('중요 알림 소리'), findsOneWidget);
    });

    testWidgets('시험 알림을 띄우고, 못 띄우면 그렇다고 한다', (tester) async {
      await open(tester, _Push(shows: true));
      await tap(tester, find.text('시험 알림 보내기'));
      expect(find.textContaining('시험 알림을 띄웠어요'), findsOneWidget);
    });

    testWidgets('알림이 꺼져 있으면 시험 알림을 띄웠다고 하지 않는다', (tester) async {
      await open(tester, _Push());
      await tap(tester, find.text('시험 알림 보내기'));
      expect(find.textContaining('먼저 알림을 허용'), findsOneWidget);
    });

    testWidgets('폰이 준 상태를 읽는다', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        systemSettingsChannel,
        (call) async => {'allowed': true, 'channel': false, 'battery': true},
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(systemSettingsChannel, null),
      );
      final s = await const DeviceNotificationSetupRepository().fetchStatus();
      expect((s.allowed, s.channelOn, s.batteryExempt), (true, false, true));
      expect(s.on, isFalse);
    });
  });

  group('서버', () {
    const user = User(
      id: 'u1',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      email: 'guardian@example.com',
      createdAt: '2026-12-01T00:00:00Z',
    );

    test('내 이름·연락처와 함께 받는 보호자 수를 읽는다', () async {
      final sent = <http.Request>[];
      final repo = SupabaseSettingsRepository(
        _client(
          sent,
          (r) => r.url.path.endsWith('/members')
              ? (
                  [
                    {
                      'display_name': '보호자1',
                      'member_phones': {'phone': '01000000000'},
                    },
                  ],
                  200,
                )
              : (
                  [
                    {
                      'member': {'role': 'guardian'},
                    },
                    {
                      'member': {'role': 'staff'},
                    },
                    {'member': null},
                  ],
                  200,
                ),
        ),
        currentUser: () => user,
      );
      final p = await repo.fetchProfile();
      expect(
        (p.name, p.phone, p.maskedEmail),
        ('보호자1', '01000000000', 'g•••@example.com'),
      );
      expect(sent.single.url.queryParameters['id'], 'eq.u1');
      expect(await repo.countGuardians('h1'), 1);
      expect(sent.last.url.queryParameters['household_id'], 'eq.h1');
    });

    test('맡은 가구의 별칭을 모두 읽는다', () async {
      final sent = <http.Request>[];
      final repo = SupabaseSettingsRepository(
        _client(
          sent,
          (_) => (
            [
              {'household_id': 'h1', 'alias': '월계동 C'},
              {'household_id': 'h2', 'alias': '하계동 E'},
            ],
            200,
          ),
        ),
      );
      expect(await repo.fetchHouseholdAliases(), {
        'h1': '월계동 C',
        'h2': '하계동 E',
      });
      expect(sent.single.url.path, endsWith('/household_status'));
    });

    test('이름·연락처가 없어도 읽는다', () async {
      final repo = SupabaseSettingsRepository(
        _client(
          [],
          (_) => (
            [
              {'display_name': null, 'member_phones': null},
            ],
            200,
          ),
        ),
        currentUser: () => user,
      );
      final p = await repo.fetchProfile();
      expect((p.name, p.phone), ('', null));
    });

    test('저장 함수를 부르고, 오류를 읽을 수 있는 글로 바꾼다', () async {
      final sent = <http.Request>[];
      String? error;
      final repo = SupabaseSettingsRepository(
        _client(
          sent,
          (_) => error == null
              ? (null, 200)
              : ({'code': 'P0001', 'message': error}, 400),
        ),
      );
      await repo.updateName('');
      await repo.updatePhone(null);
      expect(sent.first.url.path, endsWith('/rpc/update_my_profile'));
      expect(jsonDecode(sent.first.body), {'p_display_name': ''});
      expect(sent.last.url.path, endsWith('/rpc/update_my_phone'));
      expect(jsonDecode(sent.last.body), {'p_phone': null});

      for (final (key, text) in [
        ('invalid_input', '전화번호를 확인'),
        ('not_guardian', '보호자만'),
        ('not_member', '다시 로그인'),
        ('boom', '저장하지 못했어요'),
      ]) {
        error = key;
        await expectLater(
          repo.updatePhone('1'),
          throwsA(
            isA<SettingsException>().having(
              (e) => e.message,
              key,
              contains(text),
            ),
          ),
        );
      }
    });

    Map<String, Object?> alert({bool visited = true}) => {
      'id': 'a1',
      'alert_no': 1,
      'household_id': 'h1',
      'kind': 'emergency',
      'stage': 'agency',
      'state': 'closed',
      'test_mode': false,
      'created_at': '2026-12-20T00:00:00Z',
      'closed_at': '2026-12-20T02:00:00Z',
      'close_reason': 'normal',
      'household': {'alias': '상계동 A'},
      'alert_actions': [
        if (visited)
          {
            'actor': 'member',
            'type': 'visit_result',
            'created_at': '2026-12-20T02:00:00Z',
            'member': {'display_name': '담당자1', 'role': 'staff'},
          },
      ],
    };

    SupabaseAlertRepository alerts(
      List<http.Request> sent, {
      bool visited = true,
      (Object?, int)? visit,
    }) => SupabaseAlertRepository(
      _client(sent, (r) {
        final one = (r.headers['Accept'] ?? '').contains('object');
        return switch (r.url.path.split('/').last) {
          'alerts' => (
            one ? alert(visited: visited) : [alert(visited: visited)],
            200,
          ),
          'visit_results' =>
            visit ??
                (
                  [
                    {
                      'visited_at': '2026-12-20T01:30:00Z',
                      'met_with': 'self',
                      'reason': 'normal',
                      'memo': '잘 지내고 계세요.',
                      'member': {'display_name': '담당자1'},
                    },
                  ],
                  200,
                ),
          'household_status' => (
            [
              {'staff_count': 1},
            ],
            200,
          ),
          _ => (<Object>[], 200),
        };
      }),
      clock: () => DateTime.utc(2026, 12, 20, 3),
    );

    test('방문 결과가 있는 알림만 결과를 더 읽어 상세와 처리 완료에 담는다', () async {
      final sent = <http.Request>[];
      final repo = alerts(sent);
      final detail = await repo.fetchDetail('a1');
      final v = detail.visit!;
      expect(v.metWith, '어르신을 만났어요');
      expect((v.reason, v.by, v.memo), ('정상', '담당자1', '잘 지내고 계세요.'));
      expect(v.visitedAt, '10:30');
      expect((detail.householdId, detail.alias), ('h1', '상계동 A'));
      expect(detail.withState(AlertState.closed).visit, isNotNull);
      expect((await repo.fetchClosed('a1')).visit, isNotNull);

      sent.clear();
      final plain = await alerts(sent, visited: false).fetchDetail('a1');
      expect(plain.visit, isNull);
      expect(sent.where((r) => r.url.path.contains('visit_results')), isEmpty);
    });

    test('방문 결과를 읽지 못해도 알림은 보인다', () async {
      final repo = alerts(
        [],
        visit: ({'code': '42501', 'message': 'permission denied'}, 403),
      );
      expect((await repo.fetchDetail('a1')).visit, isNull);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('방문 결과 카드 (글자 $scale배)', (tester) async {
        final container = ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(alerts([]))],
        );
        await pumpApp(
          tester,
          container,
          signedIn: true,
          textScale: scale,
          location: Routes.alertDetail('a1'),
        );
        expect(find.text('방문 결과'), findsOneWidget);
        expect(find.text('어르신을 만났어요 · 정상'), findsOneWidget);
        expect(find.text('잘 지내고 계세요.'), findsOneWidget);
        await goTo(tester, container, Routes.alertClosed('a1'));
        expect(find.text('방문 결과'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
