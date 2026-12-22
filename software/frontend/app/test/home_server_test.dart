// 홈(F3) 서버 연결: 가구 상태 → 화면 글자, 요청 모양, 가구 없음 안내, 1분마다 다시 읽기
import 'dart:convert';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/data/alert_rows.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/home/data/home_presenter.dart';
import 'package:anbu_guardian/features/home/data/home_rows.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/data/supabase_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

/// 2026-12-20 10:00 (KST)
final now = DateTime.utc(2026, 12, 20, 1);

DateTime kstAt(int day, int hour, int minute) =>
    DateTime.utc(2026, 12, day, hour - 9, minute);

HouseholdRow household({
  String id = 'h1',
  String status = 'normal',
  DateTime? statusAt,
  String? openAlertId,
  int openAlertCount = 0,
  String? deviceId = 'anbu-005',
  DateTime? lastSeenAt,
  DateTime? lastMotionAt,
  double? tempC = 24.04,
  double? humidity = 40.4,
  bool envSimulated = false,
  DateTime? checkStartedAt,
  int staffCount = 1,
  DateTime? sensorErrorAt,
}) => HouseholdRow(
  householdId: id,
  alias: '하계동 E',
  status: status,
  statusRank: 5,
  statusAt: statusAt ?? kstAt(20, 9, 59),
  openAlertId: openAlertId,
  openAlertCount: openAlertCount,
  deviceId: deviceId,
  lastSeenAt: lastSeenAt ?? kstAt(20, 9, 59),
  lastMotionAt: lastMotionAt ?? kstAt(20, 9, 58),
  tempC: tempC,
  humidity: humidity,
  envSimulated: envSimulated,
  checkStartedAt: checkStartedAt,
  staffCount: staffCount,
  sensorErrorAt: sensorErrorAt,
);

HourRow hour(
  int day,
  int h,
  int motion, {
  int covered = 60,
  int testN = 0,
  double? temp,
}) => HourRow(
  hour: kstAt(day, h, 0),
  motion: motion,
  coveredMin: covered,
  testN: testN,
  tempAvg: temp,
  humAvg: temp == null ? null : 40,
);

void main() {
  test('담당자가 없는 가구의 홈은 기관에 알렸다고 하지 않는다 (I3 3절)', () {
    final sos =
        presentHome(household(status: 'emergency', staffCount: 0), now: now)
            as AlertHome;
    expect(sos.description, contains('보호자에게만'));
    expect(sos.description, isNot(contains('기관에도')));
    final off =
        presentHome(household(status: 'offline', staffCount: 0), now: now)
            as OfflineHome;
    expect(off.escalation.last.label, isNot(contains('기관에도')));
  });

  test('시험 모드 시간은 기록 없음과 갈라 알린다 (A1 설계 5.3절)', () {
    final home =
        presentHome(
              household(),
              now: now,
              hours: [hour(20, 9, 0, covered: 0, testN: 12)],
              testMode: true,
            )
            as NormalHome;
    expect(home.todayMotion[9], isNull);
    expect(home.motionNote, contains('시험 모드'));
    expect(home.insight, contains('시험 모드'));

    final empty = presentHome(household(), now: now) as NormalHome;
    expect(empty.motionNote, contains('옅은 칸은 기록 없음'));
  });

  test('기기는 밤에 세지 않고 아침 7시부터 다시 센다 (펌웨어 checkNight)', () {
    NormalHome at(int h, DateTime lastMotion, {bool testMode = false}) =>
        presentHome(
              household(lastMotionAt: lastMotion),
              now: kstAt(20, h, 0),
              testMode: testMode,
            )
            as NormalHome;

    for (final h in [22, 6]) {
      final night = at(h, kstAt(19, 21, 0));
      expect(night.quietNote, '밤에는 쉬고 아침 7시부터 다시 세요');
      expect(night.thresholdLabel, '밤 시간');
      expect(night.quietFraction, 0);
    }
    // 어젯밤 11시부터 11시간이지만 기기는 7시부터 3시간을 셌다
    final morning = at(10, kstAt(19, 23, 0));
    expect(morning.quietLabel, '11시간');
    expect(morning.thresholdLabel, '밤 포함');
    expect(morning.quietFraction, closeTo(3 / 8, 0.001));
    expect(morning.quietNote, '아침 7시부터 8시간이 되면 확인을 시작해요');

    final day = at(21, kstAt(20, 17, 0));
    expect(day.thresholdLabel, '/ 8시간');
    expect(day.quietFraction, closeTo(4 / 8, 0.001));
    expect(day.quietNote, '8시간이 되면 확인을 시작해요');

    // 시험 모드의 기기는 시각으로 밤을 정하지 않는다
    expect(
      at(23, kstAt(20, 22, 0), testMode: true).quietNote,
      contains('시험 모드'),
    );
  });

  test('시간 축 글자는 놓인 자리의 실제 시각이다', () {
    List<String> axisAt(int h) =>
        (presentHome(household(), now: kstAt(20, h, 30)) as NormalHome)
            .todayAxis;
    expect(axisAt(0), ['0시', '지금']);
    expect(axisAt(9), ['0시', '5시', '지금']); // 10칸의 가운데
    expect(axisAt(23), ['0시', '6시', '12시', '18시', '지금']);
  });

  for (final status in ['normal', 'checking', 'offline']) {
    testWidgets('글자 2배: 안내가 모두 붙은 홈 $status', (tester) async {
      final state = presentHome(
        household(
          status: status,
          statusAt: kstAt(19, 9, 50),
          lastSeenAt: kstAt(19, 9, 50),
          lastMotionAt: kstAt(19, 9, 40),
          checkStartedAt: status == 'normal' ? null : kstAt(20, 9, 50),
          openAlertCount: 1,
          staffCount: 0,
          sensorErrorAt: kstAt(20, 9, 0),
          envSimulated: true,
        ),
        now: now,
        hours: [hour(20, 9, 0, covered: 0, testN: 12)],
        testMode: true,
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [homeRepositoryProvider.overrideWithValue(_Fixed(state))],
        ),
        signedIn: true,
        location: Routes.home,
        textScale: 2,
      );
      expect(find.textContaining('센서 점검 필요'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('확인 중에 끊겼으면 연결 끊김과 함께 보인다 (I3 3절)', () {
    final off =
        presentHome(
              household(
                status: 'offline',
                lastSeenAt: kstAt(20, 9, 30),
                checkStartedAt: kstAt(20, 9, 28),
                envSimulated: true,
              ),
              now: now,
            )
            as OfflineHome;
    expect(off.note, startsWith('확인 중 끊김'));
    expect(off.lastRecord.envText, contains('°C (시험)'));
  });

  test('다시 연결된 뒤 남은 열린 알림을 정상 홈에서도 알린다', () {
    final home = presentHome(household(openAlertCount: 1), now: now);
    expect(home, isA<NormalHome>());
    expect(home.deviceLabel, 'anbu-005 · 열린 알림 1개');
  });

  test('대답 없음 뒤에 늦게 버튼을 누르셨으면 홈에서도 알린다', () {
    final home =
        presentHome(
              household(status: 'alert', openAlertId: 'a1'),
              now: now,
              alert: AlertRow(
                id: 'a1',
                alertNo: 1,
                householdId: 'h1',
                alias: null,
                kind: 'no_response',
                stage: 'guardian',
                state: 'open',
                testMode: false,
                createdAt: kstAt(20, 9, 30),
                actions: [
                  ActionRow(
                    actor: 'system',
                    type: 'check_ok_late',
                    createdAt: kstAt(20, 9, 42),
                  ),
                ],
              ),
            )
            as AlertHome;
    expect(home.description, endsWith('09:42에 늦게 버튼을 누르셨어요.'));
  });

  test('다시 연결됐지만 닫지 않은 끊김 알림은 다시 연결됐다고 보인다', () {
    final home =
        presentHome(
              household(status: 'alert', openAlertId: 'a1'),
              now: now,
              alert: AlertRow(
                id: 'a1',
                alertNo: 1,
                householdId: 'h1',
                alias: null,
                kind: 'offline',
                stage: 'agency',
                state: 'acknowledged',
                testMode: false,
                createdAt: kstAt(19, 23, 0),
                occurredAt: kstAt(19, 22, 0),
                actions: [
                  ActionRow(
                    actor: 'system',
                    type: 'reconnected',
                    createdAt: kstAt(20, 8, 0),
                  ),
                ],
              ),
            )
            as AlertHome;
    expect(home.title, '기기가 다시 연결됐어요');
    expect(home.description, contains('12.19 22:00 이후 끊겼다가 08:00에'));
  });

  group('정상(B1)', () {
    test('마지막 움직임·소식·온습도와 오늘 시간별 움직임을 보인다', () {
      final home =
          presentHome(
                household(),
                now: now,
                hours: [
                  hour(19, 23, 5), // 어제: 오늘 그래프에 넣지 않는다
                  hour(20, 0, 1, temp: 22.5),
                  hour(20, 7, 17, temp: 23.0),
                  hour(20, 8, 9, covered: 0), // 기록 없음
                ],
              )
              as NormalHome;

      expect(home.alias, '하계동 E');
      expect(home.deviceLabel, 'anbu-005');
      expect(home.checkedAt, '09:59 기준');
      expect(home.quietLabel, '2분');
      expect(home.thresholdLabel, '/ 8시간');
      expect(home.lastMotionText, '09:58에 움직임이 있었어요');
      expect(home.lastSeenText, '1분 전에 기기 소식이 왔어요');
      expect(home.env.temperatureLabel, '24.0°C');
      expect(home.env.humidityLabel, '40%');
      expect(home.env.temperatures, [22.5, 23.0]);
      // 0시부터 지금(10시)까지 11칸. 행이 없거나 덮인 분이 0이면 null.
      expect(home.todayMotion, hasLength(11));
      expect(home.todayMotion[0], 1);
      expect(home.todayMotion[1], isNull);
      expect(home.todayMotion[7], 17);
      expect(home.todayMotion[8], isNull);
      expect(home.todayAxis, ['0시', '6시', '지금']);
      expect(home.insight, '7시에 가장 많이 움직였어요');
    });

    test('서버 갱신이 3분보다 늦으면 지연을, 시험 모드면 판정값 대신 시험 모드를 보인다', () {
      final home =
          presentHome(
                household(statusAt: kstAt(20, 9, 50), envSimulated: true),
                now: now,
                testMode: true,
              )
              as NormalHome;
      expect(home.checkedAt, '09:50 기준');
      expect(home.deviceLabel, 'anbu-005 · 서버 갱신 지연');
      expect(home.thresholdLabel, '시험 모드');
      expect(home.env.temperatureLabel, '24.0°C (시험)');
      expect(home.insight, '오늘 받은 움직임 기록이 아직 없어요');
    });
  });

  test('확인 중(B2)은 여쭤본 횟수와 움직임 없는 구간을 보인다', () {
    final home =
        presentHome(
              household(
                status: 'checking',
                lastMotionAt: kstAt(20, 1, 55),
                checkStartedAt: kstAt(20, 9, 50),
              ),
              now: now,
              askTimes: [kstAt(20, 9, 55), kstAt(20, 9, 50)],
              hours: [hour(19, 23, 6), hour(20, 1, 3)],
            )
            as CheckingHome;
    expect(home.elapsedLabel, '8시간 5분');
    expect(home.elapsedCaption, '10분째');
    expect(home.sinceText, '01:55 이후 움직임이 없어요');
    expect(home.attempts.map((a) => (a.title, a.result, a.current)), [
      ('1번째 · 09:50', '대답 없음', false),
      ('2번째 · 09:55', '지금 여쭤보는 중', true),
      ('3번째', '기다리는 중', false),
    ]);
    // 최근 24시간: 19일 11시 ~ 20일 10시
    expect(home.motion, hasLength(checkingHours));
    expect(home.motion[12], 6); // 23시
    expect(home.motion[14], 3); // 1시
    expect(home.quietFrom, 15);
    expect(home.axis, ['11시', '17시', '23시', '5시', '지금']);
  });

  group('연결 끊김(B3)', () {
    test('끊긴 시간과 단계, 마지막 기록을 보인다', () {
      final home =
          presentHome(
                household(
                  status: 'offline',
                  lastSeenAt: kstAt(20, 5, 35),
                  lastMotionAt: kstAt(20, 5, 31),
                  tempC: 13.8,
                  humidity: 55,
                ),
                now: now,
              )
              as OfflineHome;
      expect(home.offlineLabel, '4:25');
      expect(home.sinceText, '05:35 이후 기기 소식이 없어요');
      expect(home.escalation.map((s) => (s.time, s.done)), [
        ('05:45', true),
        ('06:35', true),
        ('11:35 예정', false),
      ]);
      expect(home.lastRecord.timeLabel, '05:31 움직임');
      expect(home.lastRecord.envText, '실내 13.8°C · 습도 55%');
      expect(home.lastRecord.warning, '온도 낮음');
    });

    test('기기가 없으면 그렇다고 보이고 단계는 비운다', () {
      final home =
          presentHome(
                const HouseholdRow(
                  householdId: 'h1',
                  alias: '하계동 E',
                  status: 'offline',
                  statusRank: 3,
                ),
                now: now,
              )
              as OfflineHome;
      expect(home.deviceLabel, '등록된 기기 없음');
      expect(home.sinceText, '등록된 기기가 없어요');
      expect(home.offlineLabel, '-');
      expect(home.escalation, isEmpty);
      expect(home.lastRecord.envText, '온습도 기록 없음');
    });
  });

  test('알림·비상은 대표 알림과 누가 확인했는지를 보인다', () {
    final home =
        presentHome(
              household(
                status: 'emergency',
                openAlertId: 'a1',
                openAlertCount: 2,
              ),
              now: now,
              alert: AlertRow(
                id: 'a1',
                alertNo: 1,
                householdId: 'h1',
                alias: null,
                kind: 'emergency',
                stage: 'agency',
                state: 'acknowledged',
                testMode: true,
                createdAt: kstAt(20, 9, 59),
                actions: [
                  ActionRow(
                    actor: 'member',
                    type: 'acknowledged',
                    createdAt: kstAt(
                      20,
                      9,
                      59,
                    ).add(const Duration(seconds: 30)),
                    memberId: 'm1',
                    memberLoaded: true,
                    displayName: '보호자1',
                  ),
                ],
              ),
            )
            as AlertHome;
    expect(home.emergency, isTrue);
    expect(home.alertId, 'a1');
    expect(home.title, '[시험] 비상 버튼을 눌렀어요');
    expect(home.time, '09:59');
    expect(home.progressText, '보호자1이 09:59에 확인 · 처리 중 · 열린 알림 2개');
  });

  group('서버 요청', () {
    late List<http.Request> requests;
    late List<Map<String, Object?>> households;

    SupabaseHomeRepository repo() => SupabaseHomeRepository(
      SupabaseClient(
        'https://example.supabase.co',
        'sb_publishable_test',
        httpClient: MockClient((req) async {
          requests.add(req);
          final path = req.url.path;
          final one = (req.headers['Accept'] ?? '').contains('object');
          Object? body = const [];
          if (path.endsWith('/household_status')) body = households;
          if (path.endsWith('/device_status')) {
            body = [
              {
                'ask_times': ['2026-12-20T00:55:00+00:00'],
                'test_mode': false,
                'activity_at': null,
              },
            ];
          }
          if (path.endsWith('/alerts')) {
            body = [
              {
                'id': 'a1',
                'alert_no': 1,
                'household_id': 'h2',
                'kind': 'no_response',
                'stage': 'guardian',
                'state': 'open',
                'test_mode': false,
                'occurred_at': null,
                'created_at': '2026-12-20T00:30:00+00:00',
                'alert_actions': [],
              },
            ];
          }
          if (one && body is List) body = body.single;
          return http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }),
      ),
      clock: () => now,
    );

    Map<String, Object?> row(String id, String status, {String? alertId}) => {
      'household_id': id,
      'alias': id == 'h1' ? '하계동 E' : '중계동 B',
      'status': status,
      'status_rank': status == 'alert' ? 2 : 5,
      'status_at': '2026-12-20T00:59:00+00:00',
      'open_alert_id': alertId,
      'open_alert_count': alertId == null ? 0 : 1,
      'device_id': 'anbu-$id',
      'last_seen_at': '2026-12-20T00:59:00+00:00',
      'last_motion_at': '2026-12-20T00:58:00+00:00',
      'temp_c': 24,
      'humidity': 40,
      'env_at': '2026-12-20T00:59:00+00:00',
      'env_simulated': false,
      'check_started_at': null,
      'ask_count': 0,
      'staff_count': 0,
      'sensor_error_at': '2026-12-20T00:50:00+00:00',
    };

    setUp(() => requests = []);

    test('가구를 고르지 않았으면 가장 급한 가구를 보이고 그 알림을 읽는다', () async {
      households = [row('h2', 'alert', alertId: 'a1'), row('h1', 'normal')];
      final home = await repo().fetchHome(null) as AlertHome;
      expect(home.householdId, 'h2');
      expect(home.alertId, 'a1');
      final q = requests.first.url.queryParameters;
      expect(q['order'], 'status_rank.asc.nullslast,alias.asc.nullslast');
      expect(requests[1].url.path, endsWith('/alerts'));
      expect(requests[1].url.queryParameters['id'], 'eq.a1');
    });

    test('고른 가구가 정상이면 오늘 시간별 활동과 기기 상태를 읽는다', () async {
      households = [row('h2', 'alert', alertId: 'a1'), row('h1', 'normal')];
      final home = await repo().fetchHome('h1');
      expect(home, isA<NormalHome>());
      final paths = requests.map((r) => r.url.path.split('/').last).toList();
      expect(paths, ['household_status', 'hourly_activity', 'device_status']);
      final hours = requests[1].url.queryParameters;
      expect(hours['household_id'], 'eq.h1');
      // 오늘 0시(KST)와 24시간 전 가운데 이른 쪽부터
      expect(hours['hour'], 'gte.2026-12-19T01:00:00.000Z');
      expect(
        requests.first.url.queryParameters['select'],
        allOf(contains('staff_count'), contains('sensor_error_at')),
      );
      expect(home.deviceLabel, 'anbu-h1 · 센서 점검 필요 · 아직 기관에 연결되지 않음');
      expect((home as NormalHome).insight, contains('집계 전'));
      final device = requests[2].url.queryParameters;
      expect(device['device_id'], 'eq.anbu-h1');
      expect(device['household_id'], 'eq.h1');
    });

    test('내 가구가 아닌 ID(개발용 가짜 가구)면 가장 급한 가구로 돌아간다', () async {
      households = [row('h1', 'normal')];
      final home = await repo().fetchHome(MockHomeRepository.offlineId);
      expect(home.householdId, 'h1');
    });

    test('연결된 가구가 없으면 NoHouseholdException', () async {
      households = [];
      expect(repo().fetchHome(null), throwsA(isA<NoHouseholdException>()));
    });
  });

  testWidgets('연결된 가구가 없으면 홈에 그렇게 안내한다', (tester) async {
    final container = ProviderContainer(
      overrides: [homeRepositoryProvider.overrideWithValue(_NoHousehold())],
    );
    await pumpApp(tester, container, signedIn: true, location: Routes.home);
    expect(find.text('연결된 가구가 없어요.\n기기를 등록하면 여기에 보여요.'), findsOneWidget);
  });

  testWidgets('다른 사람이 로그인하면 앞사람의 홈을 보이지 않는다', (tester) async {
    final repo = _Switching();
    final container = ProviderContainer(
      overrides: [homeRepositoryProvider.overrideWithValue(repo)],
    );
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.home,
    );
    expect(find.text('10:05 기준'), findsOneWidget);

    await container.read(authSessionProvider.notifier).signOut();
    await tester.pumpAndSettle();
    repo.error = const NoHouseholdException();
    container.read(authSessionProvider.notifier).signIn();
    router.go(Routes.home);
    await tester.pumpAndSettle();
    expect(find.text('10:05 기준'), findsNothing);
    expect(find.textContaining('연결된 가구가 없어요'), findsOneWidget);
  });

  testWidgets('보던 중에 가구 연결이 끊기면 옛 홈을 남기지 않는다', (tester) async {
    final repo = _Switching();
    await pumpApp(
      tester,
      ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(repo)],
      ),
      signedIn: true,
      location: Routes.home,
    );
    repo.error = const NoHouseholdException();
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('10:05 기준'), findsNothing);
    expect(find.textContaining('연결된 가구가 없어요'), findsOneWidget);
  });

  testWidgets('로그인해 있으면 홈을 1분마다 서버에서 다시 읽는다', (tester) async {
    final counting = _Counting();
    final container = ProviderContainer(
      overrides: [homeRepositoryProvider.overrideWithValue(counting)],
    );
    await pumpApp(tester, container, signedIn: true, location: Routes.home);
    final first = counting.calls;
    expect(first, greaterThan(0));

    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(counting.calls, first + 1);
  });

  testWidgets('다시 읽기가 실패해도 받아 둔 홈을 그대로 보인다', (tester) async {
    final repo = _FailsLater();
    final container = ProviderContainer(
      overrides: [homeRepositoryProvider.overrideWithValue(repo)],
    );
    await pumpApp(tester, container, signedIn: true, location: Routes.home);
    expect(find.text('10:05 기준'), findsOneWidget);

    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(repo.calls, greaterThan(1));
    expect(find.text('10:05 기준'), findsOneWidget);
    expect(find.text('정보를 불러오지 못했어요.'), findsNothing);
  });
}

class _Fixed implements HomeRepository {
  _Fixed(this.state);
  final HomeState state;

  @override
  Future<HomeState> fetchHome(String? householdId) async => state;
}

/// [error]를 넣으면 그때부터 실패한다
class _Switching implements HomeRepository {
  Object? error;

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    if (error case final e?) throw e;
    return const MockHomeRepository().fetchHome(householdId);
  }
}

class _FailsLater implements HomeRepository {
  int calls = 0;

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    if (calls++ > 0) throw Exception('network');
    return const MockHomeRepository().fetchHome(householdId);
  }
}

class _NoHousehold implements HomeRepository {
  @override
  Future<HomeState> fetchHome(String? householdId) async =>
      throw const NoHouseholdException();
}

class _Counting implements HomeRepository {
  int calls = 0;

  @override
  Future<HomeState> fetchHome(String? householdId) {
    calls++;
    return const MockHomeRepository().fetchHome(householdId);
  }
}
