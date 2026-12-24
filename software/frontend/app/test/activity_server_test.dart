// 활동(F8) 서버 연결: 시간 칸 → 오늘·7일 화면 값, 시험 모드·기록 없음 안내, 요청 모양
import 'dart:convert';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/activity/data/activity_presenter.dart';
import 'package:anbu_guardian/features/activity/data/supabase_activity_repository.dart';
import 'package:anbu_guardian/features/activity/domain/activity_models.dart';
import 'package:anbu_guardian/features/activity/domain/activity_repository.dart';
import 'package:anbu_guardian/features/activity/presentation/activity_providers.dart';
import 'package:anbu_guardian/features/alerts/data/alert_rows.dart';
import 'package:anbu_guardian/features/home/data/home_rows.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

/// 2026-12-20(일) 10:30 (KST)
final now = DateTime.utc(2026, 12, 20, 1, 30);

DateTime kstAt(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 9, minute);

HouseholdRow household({
  String? deviceId = 'anbu-005',
  DateTime? statusAt,
  bool noStatus = false,
  double? tempC = 24.04,
  double? humidity = 40.4,
  DateTime? envAt,
}) => HouseholdRow(
  householdId: 'h1',
  alias: '하계동 E',
  status: 'normal',
  statusRank: 5,
  statusAt: noStatus ? null : statusAt ?? kstAt(20, 10, 29),
  deviceId: deviceId,
  tempC: tempC,
  humidity: humidity,
  envAt: envAt ?? kstAt(20, 10, 29),
);

/// 서버가 주는 모양 그대로 읽는다 (`temp`·`hum`은 [최저, 평균, 최고])
HourRow hour(
  int day,
  int h, {
  int motion = 0,
  int covered = 60,
  int testN = 0,
  List<double>? temp,
  List<double>? hum,
}) => HourRow.fromJson({
  'hour': kstAt(day, h).toIso8601String(),
  'motion': motion,
  'covered_min': covered,
  'test_n': testN,
  'temp': temp,
  'hum': hum,
});

/// 시험 모드 기기의 시간 칸: 서버가 기록을 모두 빼서 덮인 분이 0이다
List<HourRow> testModeHours(int fromDay) => [
  for (var d = fromDay; d <= 20; d++)
    for (var h = 0; h < (d == 20 ? 11 : 24); h++)
      hour(d, h, covered: 0, testN: 60),
];

AlertRow alert(
  String kind,
  DateTime at, {
  bool test = false,
  String id = 'a',
}) => AlertRow(
  id: id,
  alertNo: 1,
  householdId: 'h1',
  alias: '하계동 E',
  kind: kind,
  stage: 'guardian',
  state: 'closed',
  testMode: test,
  createdAt: at,
  occurredAt: at,
);

void main() {
  group('오늘 (C2)', () {
    test('기록이 있는 시간만 세고, 없는 시간은 0이 아니라 빈 칸이다', () {
      final d = presentToday(
        household(),
        now: now,
        hours: [
          // 어제 0~9시 3회씩
          for (var h = 0; h < 10; h++) hour(19, h, motion: 3),
          for (var h = 0; h < 6; h++) hour(20, h),
          hour(20, 6, motion: 2, temp: [20.5, 21.0, 21.5], hum: [40, 41, 42]),
          hour(20, 7, motion: 4),
          hour(20, 8, covered: 0),
          hour(20, 9, motion: 12, covered: 30),
          hour(20, 10, motion: 5, covered: 30),
        ],
      );
      expect(d.hourlyMotion, [0, 0, 0, 0, 0, 0, 2, 4, null, 12, 5]);
      expect(d.nowIndex, 10);
      expect(d.motionCount, '23회');
      // 진행 중인 10시는 빼고 끝난 시간끼리 견준다
      expect(d.motionCompare, '어제 10시까지 30회');
      expect(d.longestRest, '6시간');
      expect(d.longestRestRange, '0시 ~ 6시 · 밤 포함');
      expect(d.motionNote, '시간별 감지 횟수 · 옅은 칸은 기록 없음');
      expect((d.statusBadge, d.live), ('10:29 기준', true));
      expect(d.notice, isNull);
      expect(d.temperatures, hasLength(11));
      expect(d.temperatures[6], 21.0);
      expect(d.temperatures[5], isNull);
      expect(d.humidities[6], 41);
      expect(d.temperatureNow, '지금 24.0°C');
      expect(d.humidityNow, '지금 40%');
    });

    test('빈 칸이 있는 시간은 움직임이 0이어도 쉰 시간으로 세지 않는다', () {
      final d = presentToday(
        household(),
        now: now,
        hours: [
          hour(20, 3, covered: 55),
          hour(20, 4),
          hour(20, 5),
          hour(20, 6, motion: 1),
        ],
      );
      expect(d.longestRest, '2시간');
      expect(d.longestRestRange, '4시 ~ 6시 · 밤 포함');

      final busy = presentToday(
        household(),
        now: now,
        hours: [hour(20, 9, motion: 1)],
      );
      expect(busy.longestRest, '-');
      expect(busy.longestRestRange, '한 시간 내내 쉰 때가 없어요');
    });

    test('시험 모드 기기는 0회가 아니라 시험 모드라서 비었다고 알린다', () {
      final d = presentToday(
        household(),
        now: now,
        hours: testModeHours(19),
        testMode: true,
      );
      expect(d.hourlyMotion, everyElement(isNull));
      expect(d.motionCount, '시험 모드');
      expect(d.motionCompare, '어제 이 시간은 기록 없음');
      expect((d.longestRest, d.longestRestRange), ('-', '시험 모드'));
      expect((d.statusBadge, d.live), ('시험 모드', false));
      expect(d.motionNote, '시간별 감지 횟수 · 시험 모드 기록은 빼요');
      // 홈(F3)과 같은 말
      expect(d.notice, '시험 모드라 오늘 움직임을 그래프에 넣지 않았어요');
      expect(d.temperatures, everyElement(isNull));

      // 시간 칸이 아직 하나도 없어도 기기가 시험 모드면 같다
      final empty = presentToday(household(), now: now, testMode: true);
      expect(empty.motionCount, '시험 모드');
      expect(empty.notice, '시험 모드라 오늘 움직임을 그래프에 넣지 않았어요');
    });

    test('기록이 없거나 기기가 없거나 집계 전이면 그렇다고 알린다', () {
      final none = presentToday(household(), now: now);
      expect(none.motionCount, '기록 없음');
      expect(none.longestRestRange, '기록 없음');
      expect(none.hourlyMotion, List.filled(11, null));
      expect(none.notice, '오늘 받은 움직임 기록이 아직 없어요');

      final noDevice = presentToday(
        household(deviceId: null, noStatus: true, tempC: null, humidity: null),
        now: now,
      );
      expect(noDevice.notice, startsWith('등록된 기기가 없어요'));
      expect((noDevice.statusBadge, noDevice.live), ('기기 없음', false));
      expect(noDevice.temperatureNow, '온도 기록 없음');
      expect(noDevice.humidityNow, '습도 기록 없음');

      final pending = presentToday(
        household(),
        now: now,
        hours: [hour(20, 9, motion: 3)],
        activityPending: true,
      );
      expect(pending.motionCount, '집계 전');
      expect(pending.statusBadge, '집계 전');
      expect(pending.notice, '움직임 기록은 아직 집계 전이에요');
    });

    test('0시대에는 어제와 견주지 않고, 오래된 온습도는 언제 값인지 쓴다', () {
      final d = presentToday(
        household(envAt: kstAt(19, 23, 50)),
        now: kstAt(20, 0, 20),
        hours: [hour(20, 0, motion: 1, covered: 20)],
      );
      expect(d.hourlyMotion, [1]);
      expect(d.motionCompare, '어제와는 1시부터 견줘요');
      expect(d.temperatureNow, '12.19 23:50 24.0°C');
    });

    test('서버 갱신이 늦으면 기준 시각 대신 지연을 알린다', () {
      final d = presentToday(household(statusAt: kstAt(20, 10, 20)), now: now);
      expect((d.statusBadge, d.live), ('서버 갱신 지연', false));
    });
  });

  group('7일 (C3)', () {
    test('날마다 기록이 있는 시간만 더하고, 기록이 없는 날은 null이다', () {
      final w = presentWeek(
        household(),
        now: now,
        installedAt: kstAt(16, 0),
        hours: [
          // 6일 전보다 앞선 칸은 읽어도 넣지 않는다
          hour(13, 12, motion: 99),
          for (var h = 0; h < 24; h++) hour(14, h, motion: 2),
          for (var h = 0; h < 24; h++)
            hour(
              16,
              h,
              motion: 1,
              temp: h == 0 ? [14.6, 18.0, 25.2] : null,
              hum: h == 0 ? [35.0, 40.0, 47.5] : null,
            ),
          hour(19, 0, motion: 6),
          for (var h = 0; h < 10; h++) hour(20, h, motion: 1),
          hour(20, 10, motion: 1, covered: 30),
        ],
        alerts: [
          alert('no_response', kstAt(14, 9)),
          alert('temp_high', kstAt(18, 15)),
          alert('temp_low', kstAt(19, 6)),
          alert('emergency', kstAt(19, 7), test: true),
          // 30일보다 오래된 알림
          alert('offline', DateTime.utc(2026, 11, 1)),
        ],
      );
      expect(w.dayLabels, ['월', '화', '수', '목', '금', '토', '오늘']);
      expect(w.dailyMotion, [48, null, 24, null, null, 6, 11]);
      // 오늘(진행 중)과 기록이 없는 날은 평균에 넣지 않는다: (48 + 24 + 6) / 3
      expect(w.average, '평균 26회');
      // 연결(16일 0시)부터 지금(20일 10시)까지 끝난 106시간 가운데 35시간만 기록이 있다
      expect(w.motionNote, '하루 감지 횟수 · 빠진 시간 71개 · 기록 33%');
      expect(w.temperatures, hasLength(6 * 24 + 11));
      expect(w.temperatures[2 * 24], 18.0);
      // 범위는 최저·최고로 만든다
      expect(w.temperatureRange, '온도 14~26°C');
      expect(w.humidityRange, '습도 35~48%');
      expect(w.notice, isNull);

      expect(
        [for (final r in w.reasons) (r.kind, r.count, r.label)],
        [
          (AlertReasonKind.emergency, 0, '비상 버튼'),
          (AlertReasonKind.noResponse, 1, '대답 없음 (12.14)'),
          (AlertReasonKind.temperature, 2, '실내 온도 (12.19)'),
          (AlertReasonKind.offline, 0, '연결 끊김'),
        ],
      );
      expect(w.reasonTotal, 3);
      expect(w.reasonNote, '알림이 온 이유 · 시험 알림 1건은 빼요');
    });

    test('빠진 시간이 없으면 설명을 덧붙이지 않는다', () {
      final w = presentWeek(
        household(),
        now: now,
        installedAt: kstAt(20, 8, 30),
        hours: [hour(20, 8), hour(20, 9, motion: 2)],
      );
      expect(w.motionNote, '하루 감지 횟수');
      expect(w.dailyMotion.last, 2);
      expect(w.average, '기록 없음');
    });

    test('시험 모드 기기는 7일이 모두 비고, 시험 알림은 세지 않는다', () {
      final w = presentWeek(
        household(),
        now: now,
        hours: testModeHours(14),
        alerts: [
          alert('no_response', kstAt(19, 9), test: true),
          alert('emergency', kstAt(20, 9), test: true),
        ],
        testMode: true,
      );
      expect(w.dailyMotion, List.filled(7, null));
      expect(w.average, '기록 없음');
      expect(w.motionNote, '하루 감지 횟수 · 시험 모드 기록은 빼요');
      expect(w.notice, '시험 모드라 최근 7일 움직임을 그래프에 넣지 않았어요');
      expect(w.temperatures, everyElement(isNull));
      expect(w.temperatureRange, '온도 기록 없음');
      expect(w.humidityRange, '습도 기록 없음');
      expect(w.reasonTotal, 0);
      expect(w.reasonNote, '알림이 온 이유 · 시험 알림 2건은 빼요');
    });

    test('기록이 하나도 없으면 그렇다고 알린다', () {
      final w = presentWeek(household(), now: now);
      expect(w.notice, '최근 7일 동안 받은 움직임 기록이 없어요');
      expect(w.reasonNote, '알림이 온 이유');
    });
  });

  group('서버 요청', () {
    late List<http.Request> requests;
    late List<Map<String, Object?>> households;
    late bool deviceTest;
    late List<Map<String, Object?>> hourRows;

    SupabaseActivityRepository repo() => SupabaseActivityRepository(
      SupabaseClient(
        'https://example.supabase.co',
        'sb_publishable_test',
        httpClient: MockClient((req) async {
          requests.add(req);
          final path = req.url.path;
          final one = (req.headers['Accept'] ?? '').contains('object');
          Object? body = switch (path.split('/').last) {
            'household_status' => households,
            'device_status' => [
              {'test_mode': deviceTest, 'activity_at': '2026-12-20T01:29:00Z'},
            ],
            'device_assignments' => [
              {'valid_from': '2026-12-01T00:00:00+00:00'},
            ],
            'hourly_activity' => hourRows,
            'alerts' => [
              {
                'id': 'a1',
                'household_id': 'h1',
                'kind': 'no_response',
                'stage': 'guardian',
                'state': 'closed',
                'test_mode': true,
                'occurred_at': null,
                'created_at': '2026-12-19T00:00:00+00:00',
              },
            ],
            _ => const [],
          };
          if (one && body is List) body = body.isEmpty ? null : body.single;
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

    Map<String, Object?> row(String id) => {
      'household_id': id,
      'alias': id == 'h1' ? '하계동 E' : '중계동 B',
      'status': 'normal',
      'status_rank': 5,
      'status_at': '2026-12-20T01:29:00+00:00',
      'device_id': 'anbu-$id',
      'temp_c': 24,
      'humidity': 40,
      'env_at': '2026-12-20T01:29:00+00:00',
    };

    setUp(() {
      requests = [];
      households = [row('h2'), row('h1')];
      deviceTest = true;
      hourRows = [
        {
          'hour': '2026-12-20T00:00:00+00:00',
          'motion': 0,
          'covered_min': 0,
          'test_n': 60,
          'temp': null,
          'hum': null,
        },
      ];
    });

    Map<String, String> query(String table) => requests
        .firstWhere((r) => r.url.path.endsWith('/$table'))
        .url
        .queryParameters;

    test('오늘은 고른 가구의 어제 0시부터 시간 칸과 기기 상태를 읽는다', () async {
      final d = await repo().fetchToday('h1');
      expect(requests.first.url.path, endsWith('/household_status'));
      expect(
        {for (final r in requests.skip(1)) r.url.path.split('/').last},
        {
          'device_status',
          'device_assignments',
          'hourly_activity',
          'household_settings',
        },
      );
      // 밤 띠는 가구의 주무시는 시간(F14). 정하지 않은 가구는 기본 22~7시
      expect(query('household_settings')['household_id'], 'eq.h1');
      expect((d.nightFrom, d.nightTo), (22 * 60, 7 * 60));
      final hours = query('hourly_activity');
      expect(hours['household_id'], 'eq.h1');
      // 어제(12.19) 0시 KST
      expect(hours['hour'], 'gte.2026-12-18T15:00:00.000Z');
      expect(hours['select'], contains('covered_min'));
      expect(hours['order'], startsWith('hour.asc'));
      expect(query('device_status')['device_id'], 'eq.anbu-h1');
      expect(query('device_assignments')['valid_to'], 'is.null');
      expect(d.alias, '하계동 E');
      expect(d.motionCount, '시험 모드');
      expect(d.notice, '시험 모드라 오늘 움직임을 그래프에 넣지 않았어요');
    });

    test('7일은 6일 전 0시부터의 시간 칸과 최근 30일 알림을 읽는다', () async {
      deviceTest = false;
      hourRows = [
        {
          'hour': '2026-12-19T00:00:00+00:00',
          'motion': 7,
          'covered_min': 60,
          'test_n': 0,
          'temp': [21.0, 22.5, 23.9],
          'hum': [40.0, 42.0, 44.5],
        },
      ];
      final w = await repo().fetchWeek(null);
      final hours = query('hourly_activity');
      expect(hours['household_id'], 'eq.h2');
      expect(hours['hour'], 'gte.2026-12-13T15:00:00.000Z');
      final alerts = query('alerts');
      expect(alerts['household_id'], 'eq.h2');
      expect(alerts['created_at'], 'gte.2026-11-20T01:30:00.000Z');
      expect(alerts['select'], allOf(contains('kind'), contains('test_mode')));
      expect(w.dailyMotion, [null, null, null, null, null, 7, null]);
      expect(w.temperatureRange, '온도 21~24°C');
      expect(w.reasonTotal, 0);
      expect(w.reasonNote, contains('시험 알림 1건'));
    });

    test('연결된 가구가 없으면 NoHouseholdException', () async {
      households = [];
      expect(repo().fetchToday(null), throwsA(isA<NoHouseholdException>()));
      expect(repo().fetchWeek(null), throwsA(isA<NoHouseholdException>()));
    });
  });

  group('화면', () {
    ProviderContainer container(ActivityRepository repo) => ProviderContainer(
      overrides: [activityRepositoryProvider.overrideWithValue(repo)],
    );

    for (final scale in [1.0, 2.0]) {
      testWidgets('시험 모드면 그래프 대신 까닭을 보인다 (글자 $scale배)', (tester) async {
        await pumpApp(
          tester,
          container(_TestMode()),
          signedIn: true,
          location: Routes.activity,
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('시험 모드라 오늘 움직임을 그래프에 넣지 않았어요'), findsOneWidget);
        expect(find.text('시험 모드'), findsWidgets);

        await tap(tester, find.text('7일'));
        expect(tester.takeException(), isNull);
        expect(find.text('시험 모드라 최근 7일 움직임을 그래프에 넣지 않았어요'), findsOneWidget);
        expect(find.text('0건'), findsOneWidget);
      });
    }

    testWidgets('연결된 가구가 없으면 등록하라고 안내한다', (tester) async {
      await pumpApp(
        tester,
        container(_NoHousehold()),
        signedIn: true,
        location: Routes.activity,
      );
      expect(find.text('연결된 가구가 없어요.\n기기를 등록하면 여기에 보여요.'), findsOneWidget);
      expect(find.text('기기 등록하기'), findsOneWidget);
    });
  });
}

/// 두 시연 기기처럼 시험 모드인 가구
class _TestMode implements ActivityRepository {
  @override
  Future<TodayActivity> fetchToday(String? householdId) async => presentToday(
    household(),
    now: now,
    hours: testModeHours(19),
    testMode: true,
  );

  @override
  Future<WeekActivity> fetchWeek(String? householdId) async => presentWeek(
    household(),
    now: now,
    hours: testModeHours(14),
    alerts: [alert('no_response', kstAt(19, 9), test: true)],
    testMode: true,
  );
}

class _NoHousehold implements ActivityRepository {
  @override
  Future<TodayActivity> fetchToday(String? householdId) =>
      Future.error(const NoHouseholdException());

  @override
  Future<WeekActivity> fetchWeek(String? householdId) =>
      Future.error(const NoHouseholdException());
}
