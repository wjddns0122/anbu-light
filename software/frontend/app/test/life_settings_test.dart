// 생활 시간 (F14): 값 검사·자정 넘김·10분 단위, 외출 빠른 선택의 날짜 계산(한국 시간),
// 서버 값 읽기·저장, 홈·활동에 반영, C5 요약 줄, C6 화면, B13 외출 중 홈, 글자 2배
import 'dart:async';
import 'dart:convert';

import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/router/app_shell.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/widgets/charts/app_bar_chart.dart';
import 'package:anbu_guardian/features/activity/data/activity_presenter.dart';
import 'package:anbu_guardian/features/activity/data/mock_activity_repository.dart';
import 'package:anbu_guardian/features/activity/domain/activity_models.dart';
import 'package:anbu_guardian/features/activity/presentation/activity_providers.dart';
import 'package:anbu_guardian/features/alerts/data/alert_rows.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_models.dart';
import 'package:anbu_guardian/features/home/data/home_presenter.dart';
import 'package:anbu_guardian/features/home/data/home_rows.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/life_settings/data/life_settings_presenter.dart';
import 'package:anbu_guardian/features/life_settings/data/mock_life_settings_repository.dart';
import 'package:anbu_guardian/features/life_settings/data/supabase_life_settings_repository.dart';
import 'package:anbu_guardian/features/life_settings/domain/life_settings.dart';
import 'package:anbu_guardian/features/life_settings/domain/life_settings_repository.dart';
import 'package:anbu_guardian/features/life_settings/presentation/life_settings_providers.dart';
import 'package:anbu_guardian/features/settings/data/mock_settings_repository.dart';
import 'package:anbu_guardian/features/settings/presentation/settings_providers.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

/// 한국 시간 y.m.d h:mi (UTC 순간으로)
DateTime kstAt(int y, int m, int d, int h, [int mi = 0]) =>
    DateTime.utc(y, m, d, h, mi).subtract(const Duration(hours: 9));

int hm(int h, [int m = 0]) => h * 60 + m;

/// 저장을 모으고, 실패나 "서버에 아직 없음"을 흉내 낸다
class _Repo extends MockLifeSettingsRepository {
  _Repo({this.notReady = false});

  final bool notReady;
  Object? saveError;
  Object? fetchError;

  /// 서버는 저장했지만 답이 오지 않는다
  bool lostReply = false;
  final saves = <(String, LifeSettings)>[];

  /// 있으면 저장이 이것을 기다린다 (느린 인터넷)
  Completer<void>? saving;

  @override
  Future<LifeSettings> fetch(String householdId) async {
    if (fetchError case final e?) throw e;
    return notReady ? LifeSettings.notReady : super.fetch(householdId);
  }

  @override
  Future<void> save(String householdId, LifeSettings value) async {
    saves.add((householdId, value));
    await saving?.future;
    if (saveError case final e?) throw e;
    await super.save(householdId, value);
    if (lostReply) throw TimeoutException('늦은 답');
  }
}

class _Activity extends MockActivityRepository {
  const _Activity(this.data);

  final TodayActivity data;

  @override
  Future<TodayActivity> fetchToday(String? householdId) async => data;
}

/// 여러 집을 맡아 1분마다 보이는 가구가 바뀔 수 있는 홈
class _ChangingHome extends MockHomeRepository {
  String id = MockHomeRepository.normalId;

  @override
  Future<HomeState> fetchHome(String? householdId) => super.fetchHome(id);
}

/// 홈에 보이는 집 말고 한 집을 더 맡은 보호자
class _TwoHomes extends MockSettingsRepository {
  @override
  Future<Map<String, String>> fetchHouseholdAliases() async => {
    MockHomeRepository.normalId: '하계동 E',
    'h9': '월계동 C',
  };
}

class _FixedHome extends MockHomeRepository {
  const _FixedHome(this.id);

  final String id;

  @override
  Future<HomeState> fetchHome(String? householdId) => super.fetchHome(id);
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

HouseholdRow _household({
  String status = 'normal',
  DateTime? lastMotionAt,
  DateTime? lastSeenAt,
}) => HouseholdRow(
  householdId: 'h1',
  alias: '하계동 E',
  status: status,
  statusRank: 5,
  statusAt: lastSeenAt,
  deviceId: 'anbu-005',
  lastSeenAt: lastSeenAt,
  lastMotionAt: lastMotionAt,
);

/// 바퀴를 [index]칸으로 돌린다 (사람이 돌린 것처럼 고른 값이 바뀐다)
Future<void> _turn(WidgetTester tester, String wheel, int index) async {
  final picker = tester.widget<CupertinoPicker>(
    find.descendant(
      of: find.byKey(ValueKey(wheel)),
      matching: find.byType(CupertinoPicker),
    ),
  );
  picker.scrollController!.jumpToItem(index);
  await tester.pumpAndSettle();
}

void main() {
  group('주무시는 시간 검사 (서버와 같은 규칙)', () {
    test('자정을 넘는 시간도 길이를 바르게 센다', () {
      expect(nightLengthOf(hm(22), hm(7)), hm(9));
      expect(nightLengthOf(hm(23), hm(6, 30)), hm(7, 30));
      expect(nightLengthOf(hm(1), hm(9)), hm(8));
      expect(nightLengthOf(hm(0), hm(0)), 0);
      expect(nightError(hm(23), hm(6, 30)), isNull);
      expect(nightError(hm(1), hm(9)), isNull);
      expect(nightError(hm(22), hm(7)), isNull);
    });

    test('3시간에서 14시간까지만 된다', () {
      expect(nightError(hm(22), hm(1)), isNull); // 3시간
      expect(nightError(hm(20), hm(10)), isNull); // 14시간
      expect(nightError(hm(22), hm(0, 50)), contains('지금은 2시간 50분이에요'));
      expect(nightError(hm(20), hm(10, 10)), contains('14시간 10분'));
      expect(nightError(hm(7), hm(7)), contains('3시간에서 14시간'));
      expect(nightError(hm(9), hm(23, 10)), contains('14시간 10분'));
    });

    test('밤 + 확인 시작이 24시간 이상이면 확인이 시작되지 않아 막는다', () {
      expect(idleFitsDay(hm(19, 10), hm(7), 720), isTrue); // 11시간 50분 + 12시간
      expect(idleFitsDay(hm(19), hm(7), 720), isFalse); // 12시간 + 12시간
      expect(idleFitsDay(hm(18), hm(8), 480), isTrue); // 14시간 + 8시간
      expect(idleError(hm(19, 10), hm(7), 720), isNull);
      expect(
        idleError(hm(19), hm(7), 720),
        '주무시는 시간이 12시간이라 확인 시작 12시간이면 깨어 계신 동안 여쭤보지 못해요. 더 짧게 골라 주세요.',
      );
      expect(idleError(hm(18), hm(8), 720), contains('14시간이라'));
      // 주무시는 시간 자체가 틀리면 그 까닭만 보인다
      expect(idleError(hm(18), hm(8, 10), 720), isNull);
      for (final idle in idleLimitChoices.where((c) => c < 720)) {
        expect(idleError(hm(18), hm(8), idle), isNull);
      }
    });

    test('시각은 10분 단위다', () {
      expect(nightError(hm(22, 5), hm(7)), '시각은 10분 단위로 골라 주세요.');
      expect(nightError(hm(22), hm(6, 59)), '시각은 10분 단위로 골라 주세요.');
    });

    test('시작은 밤에 들고 끝은 들지 않는다. 걸친 시간 칸은 밤으로 친다', () {
      const s = LifeSettings(nightFrom: 23 * 60, nightTo: 6 * 60 + 30);
      expect(isNightMinuteOf(s.nightFrom, s.nightTo, hm(23)), isTrue);
      expect(isNightMinuteOf(s.nightFrom, s.nightTo, hm(22, 59)), isFalse);
      expect(isNightMinuteOf(s.nightFrom, s.nightTo, hm(6, 29)), isTrue);
      expect(isNightMinuteOf(s.nightFrom, s.nightTo, hm(6, 30)), isFalse);
      expect(
        [
          for (var h = 0; h < 24; h++)
            if (s.nightTouchesHour(h)) h,
        ],
        [0, 1, 2, 3, 4, 5, 6, 23],
      );
      const early = LifeSettings(nightFrom: 60, nightTo: 9 * 60);
      expect(early.isNightAt(kstAt(2026, 12, 25, 0, 30)), isFalse);
      expect(early.isNightAt(kstAt(2026, 12, 25, 8, 50)), isTrue);
    });

    test('일어나시는 시각과 다음 주무시는 시각 (한국 시간)', () {
      const s = LifeSettings(nightFrom: 23 * 60, nightTo: 6 * 60 + 30);
      final noon = kstAt(2026, 12, 25, 12);
      expect(s.lastWake(noon), kstAt(2026, 12, 25, 6, 30));
      expect(s.nextNight(noon), kstAt(2026, 12, 25, 23));
      // UTC로는 아직 전날이지만 한국은 1월 1일 새벽
      final dawn = kstAt(2027, 1, 1, 5);
      expect(s.lastWake(dawn), kstAt(2026, 12, 31, 6, 30));
      expect(s.nextNight(dawn), kstAt(2027, 1, 1, 23));
    });
  });

  group('외출 빠른 선택 (한국 시간 18시)', () {
    test('오늘 저녁까지는 18시가 지나면 고를 수 없고, 가장 짧은 것은 내일까지다', () {
      final before = kstAt(2026, 12, 25, 17, 59);
      expect(AwayChoice.tonight.untilFrom(before), kstAt(2026, 12, 25, 18));
      expect(AwayChoice.tomorrow.untilFrom(before), kstAt(2026, 12, 26, 18));
      expect(AwayChoice.threeDays.untilFrom(before), kstAt(2026, 12, 28, 18));
      expect(AwayChoice.pick.untilFrom(before), isNull);

      final six = kstAt(2026, 12, 25, 18);
      expect(AwayChoice.at(before), AwayChoice.values);
      expect(AwayChoice.tonight.untilFrom(six), isNull);
      expect(AwayChoice.at(six), [
        AwayChoice.tomorrow,
        AwayChoice.threeDays,
        AwayChoice.pick,
      ]);
      // 저녁에 저장한 "내일까지"를 다시 열어도 "내일까지"다
      expect(AwayChoice.of(kstAt(2026, 12, 26, 18), six), AwayChoice.tomorrow);
    });

    test('UTC와 날짜가 다른 한국 새벽에도 한국 날짜로 센다', () {
      // 한국 1월 1일 00:30 = UTC 12월 31일 15:30
      final newYear = kstAt(2027, 1, 1, 0, 30);
      expect(newYear.day, 31);
      expect(AwayChoice.tonight.untilFrom(newYear), kstAt(2027, 1, 1, 18));
      expect(AwayChoice.tomorrow.untilFrom(newYear), kstAt(2027, 1, 2, 18));
      expect(AwayChoice.threeDays.untilFrom(newYear), kstAt(2027, 1, 4, 18));
      // 한국 12월 31일 23:59 = UTC 14:59, 달과 해를 넘긴다
      final lastMinute = kstAt(2026, 12, 31, 23, 59);
      expect(AwayChoice.tomorrow.untilFrom(lastMinute), kstAt(2027, 1, 1, 18));
      expect(AwayChoice.threeDays.untilFrom(lastMinute), kstAt(2027, 1, 3, 18));
    });

    test('저장된 끝 시각에 맞는 빠른 선택을 고른다', () {
      final now = kstAt(2026, 12, 25, 10);
      expect(AwayChoice.of(kstAt(2026, 12, 25, 18), now), AwayChoice.tonight);
      expect(AwayChoice.of(kstAt(2026, 12, 28, 18), now), AwayChoice.threeDays);
      expect(AwayChoice.of(kstAt(2026, 12, 27, 9, 30), now), AwayChoice.pick);
    });

    test('끝 시각은 지금보다 뒤, 30일 안', () {
      final now = kstAt(2026, 12, 25, 10);
      expect(awayError(now.add(const Duration(days: 30)), now), isNull);
      expect(
        awayError(now.add(const Duration(days: 30, minutes: 10)), now),
        contains('30일 안'),
      );
      expect(awayError(now, now), contains('이미 지났어요'));
    });
  });

  test('화면 글자', () {
    expect(clockText(hm(6, 30)), '06:30');
    expect(spokenTime(hm(22)), '밤 10시');
    expect(spokenTime(hm(7)), '아침 7시');
    expect(spokenTime(hm(6, 30)), '아침 6시 30분');
    expect(spokenTime(hm(1, 30)), '새벽 1시 30분');
    expect(spokenTime(0), '밤 12시');
    expect(spokenTime(hm(13)), '낮 1시');
    expect(spokenTime(hm(19)), '저녁 7시');
    expect(nightRangeShort(hm(22), hm(7)), '22~7시');
    expect(nightRangeShort(hm(23), hm(6, 30)), '23:00~06:30');
    final now = kstAt(2026, 12, 25, 10, 5);
    expect(lifeSummary(LifeSettings.defaults), '22:00~07:00 · 8시간');
    expect(
      lifeSummary(
        LifeSettings(nightFrom: hm(23), nightTo: hm(6, 30), idleLimitMin: 240),
      ),
      '23:00~06:30 · 4시간',
    );
    expect(awayUntilText(kstAt(2026, 12, 28, 18)), '12월 28일(월) 18:00까지');
    expect(
      changedText(LifeSettings(updatedAt: now, updatedBy: '보호자5')),
      '보호자5가 12.25 10:05에 바꿨어요',
    );
    expect(changedText(LifeSettings(updatedAt: now)), '12.25 10:05에 바꿨어요');
    expect(changedText(LifeSettings.defaults), contains('기본값'));
    expect(changedText(LifeSettings.notReady), contains('준비되지 않아'));
  });

  group('서버', () {
    test('행을 읽어 값으로 바꾸고, 행이 없으면 기본값이다', () async {
      final sent = <http.Request>[];
      Object? body = [
        {
          'night_from': '23:00:00',
          'night_to': '06:30:00',
          'idle_limit_min': 720,
          'away_until': '2026-12-28T09:00:00+00:00',
          'away_ended_at': '2026-12-20T03:00:00+00:00',
          'updated_at': '2026-12-25T01:05:00+00:00',
          'member': {'display_name': '보호자5'},
        },
      ];
      final repo = SupabaseLifeSettingsRepository(
        _client(sent, (_) => (body, 200)),
      );
      final s = await repo.fetch('h1');
      expect(
        (s.nightFrom, s.nightTo, s.idleLimitMin),
        (hm(23), hm(6, 30), 720),
      );
      expect(s.awayUntil, kstAt(2026, 12, 28, 18));
      expect(s.awayEndedAt, kstAt(2026, 12, 20, 12));
      expect(s.updatedBy, '보호자5');
      expect(s.ready, isTrue);
      final q = sent.single.url;
      expect(q.path, endsWith('/household_settings'));
      expect(q.queryParameters['household_id'], 'eq.h1');
      expect(q.queryParameters['limit'], '1');
      expect(q.queryParameters['select'], contains('members(display_name)'));

      body = [];
      final empty = await repo.fetch('h1');
      expect(
        (empty.nightFrom, empty.nightTo, empty.idleLimitMin),
        (defaultNightFrom, defaultNightTo, defaultIdleLimitMin),
      );
      expect(
        (empty.awayUntil, empty.updatedAt, empty.ready),
        (null, null, true),
      );
    });

    test('표가 서버에 없으면 준비 중(기본값), 바꾼 사람을 잇지 못하면 이름 없이 읽는다', () async {
      final sent = <http.Request>[];
      var code = 'PGRST205';
      final repo = SupabaseLifeSettingsRepository(
        _client(sent, (r) {
          final select = r.url.queryParameters['select']!;
          if (select.contains('members') || code == 'PGRST205') {
            return ({'code': code, 'message': 'x'}, 400);
          }
          return (
            [
              {'night_from': '21:30:00', 'night_to': '05:30:00'},
            ],
            200,
          );
        }),
      );
      final missing = await repo.fetch('h1');
      expect(missing.ready, isFalse);
      expect(missing.nightFrom, defaultNightFrom);

      code = 'PGRST200';
      final plain = await repo.fetch('h1');
      expect((plain.nightFrom, plain.nightTo), (hm(21, 30), hm(5, 30)));
      expect(plain.updatedBy, isNull);

      // 부재가 끝난 때를 읽지 못해도 나머지는 읽는다
      code = '42703';
      expect((await repo.fetch('h1')).nightFrom, hm(21, 30));

      // 홈·활동은 읽지 못해도 기본값으로 보인다
      code = '42501';
      expect(repo.fetch('h1'), throwsA(isA<PostgrestException>()));
      final fallback = await readLifeSettings(
        _client([], (_) => ({'code': '42501', 'message': 'x'}, 403)),
        'h1',
      );
      expect(fallback.nightFrom, defaultNightFrom);
    });

    test('저장 함수에 가구와 네 값을 보내고, 오류를 읽을 수 있는 글로 바꾼다', () async {
      final sent = <http.Request>[];
      Object? error;
      final repo = SupabaseLifeSettingsRepository(
        _client(
          sent,
          (_) => error == null ? ({'ok': true}, 200) : (error, 400),
        ),
      );
      await repo.save(
        'h1',
        LifeSettings(
          nightFrom: hm(23),
          nightTo: hm(6, 30),
          idleLimitMin: 360,
          awayUntil: kstAt(2026, 12, 28, 18),
        ),
      );
      expect(sent.single.url.path, endsWith('/rpc/update_household_settings'));
      expect(jsonDecode(sent.single.body), {
        'p_household_id': 'h1',
        'p_night_from': '23:00',
        'p_night_to': '06:30',
        'p_idle_limit_min': 360,
        'p_away_until': '2026-12-28T09:00:00.000Z',
      });
      await repo.save('h1', LifeSettings.defaults);
      expect(jsonDecode(sent.last.body)['p_away_until'], isNull);

      for (final (body, text) in [
        ({'code': 'PGRST202', 'message': 'not found'}, '준비 중'),
        ({'code': 'P0001', 'message': 'not_member'}, '보호자나 담당자만'),
        ({'code': 'P0001', 'message': 'invalid_input'}, '24시간보다 짧게'),
        ({'code': 'P0001', 'message': 'boom'}, '저장하지 못했어요'),
      ]) {
        error = body;
        await expectLater(
          repo.save('h1', LifeSettings.defaults),
          throwsA(
            isA<LifeSettingsException>().having(
              (e) => e.message,
              '${body['message']}',
              contains(text),
            ),
          ),
        );
      }
    });
  });

  group('홈 글자는 가구의 생활 시간을 따른다', () {
    final custom = LifeSettings(
      nightFrom: hm(23),
      nightTo: hm(6, 30),
      idleLimitMin: 720,
    );
    NormalHome at(DateTime now, DateTime lastMotion, [LifeSettings? s]) =>
        presentHome(
              _household(lastMotionAt: lastMotion, lastSeenAt: now),
              now: now,
              settings: s ?? custom,
            )
            as NormalHome;

    test('확인 시작·주무시는 시간·일어나시는 시간', () {
      final night = at(kstAt(2026, 12, 25, 23, 30), kstAt(2026, 12, 25, 21));
      expect(night.quietNote, '밤에는 쉬고 아침 6시 30분부터 다시 세요');
      expect(night.thresholdLabel, '밤 시간');

      // 밤 10시는 이 가구에선 아직 낮이다
      final ten = at(kstAt(2026, 12, 25, 22), kstAt(2026, 12, 25, 21));
      expect(ten.thresholdLabel, '/ 12시간');

      // 어젯밤부터 움직임이 없으면 06:30부터 센다
      final morning = at(kstAt(2026, 12, 25, 10), kstAt(2026, 12, 24, 22));
      expect(morning.thresholdLabel, '밤 포함');
      expect(morning.quietFraction, closeTo(3.5 / 12, 0.001));
      expect(morning.quietNote, '아침 6시 30분부터 12시간이 되면 확인을 시작해요');

      // 12시간이 차기 전에 주무실 시간이 된다
      expect(
        at(kstAt(2026, 12, 25, 14), kstAt(2026, 12, 25, 13)).quietNote,
        '밤 11시부터 쉬고 아침 6시 30분부터 다시 세요',
      );
      final day = at(kstAt(2026, 12, 25, 10), kstAt(2026, 12, 25, 9));
      expect(day.quietNote, '12시간이 되면 확인을 시작해요');
      expect(day.quietFraction, closeTo(1 / 12, 0.001));
    });

    test('외출 중이면 확인을 쉬고, 끊겨도 보호자·기관 알림은 쉰다고 한다', () {
      final now = kstAt(2026, 12, 25, 10);
      final away = LifeSettings(awayUntil: kstAt(2026, 12, 28, 18));
      expect(at(now, kstAt(2026, 12, 25, 9), away).quietNote, '외출 중이라 확인을 쉬어요');
      // 마지막 움직임보다 먼저 끝난 외출은 상관없다
      expect(
        at(
          now,
          kstAt(2026, 12, 25, 9),
          LifeSettings(awayUntil: kstAt(2026, 12, 25, 8)),
        ).quietNote,
        '8시간이 되면 확인을 시작해요',
      );
      final offline =
          presentHome(
                _household(
                  status: 'offline',
                  lastSeenAt: kstAt(2026, 12, 25, 7),
                ),
                now: now,
                settings: away,
              )
              as OfflineHome;
      expect(offline.escalation.map((s) => s.label), [
        '10분 · 끊김 표시',
        '외출 중이라 보호자·기관 알림은 쉬어요',
      ]);
      expect(offline.escalation.last.time, '12.28 18:00까지');
    });

    test('외출이 끝나면 정상 홈도 끝난 때부터 다시 센다 (펌웨어 checkIdle)', () {
      final end = LifeSettings(awayUntil: kstAt(2026, 12, 25, 18));
      // 마지막 움직임 09:00, 18:00에 외출이 끝났고 아직 안 오셨다
      final evening = at(
        kstAt(2026, 12, 25, 18, 5),
        kstAt(2026, 12, 25, 9),
        end,
      );
      expect(evening.quietFraction, closeTo(5 / 480, 0.001));
      expect(evening.thresholdLabel, '외출 포함');
      expect(evening.quietNote, '밤 10시부터 쉬고 아침 7시부터 다시 세요');

      // 앱에서 일찍 끝냈고, 밤이 되기 전에 확인 시작이 찬다
      final early = at(
        kstAt(2026, 12, 25, 11),
        kstAt(2026, 12, 23, 9),
        LifeSettings(awayEndedAt: kstAt(2026, 12, 25, 10)),
      );
      expect(early.quietFraction, closeTo(1 / 8, 0.001));
      expect(early.quietNote, '외출이 끝난 때부터 8시간이 되면 확인을 시작해요');

      // 돌아와 움직이셨으면 그 움직임부터다
      final home = at(
        kstAt(2026, 12, 25, 12),
        kstAt(2026, 12, 25, 11),
        LifeSettings(awayEndedAt: kstAt(2026, 12, 25, 10)),
      );
      expect(home.thresholdLabel, '/ 8시간');
      expect(home.quietNote, '8시간이 되면 확인을 시작해요');

      // 다음 날에는 일어나시는 시각부터다
      final next = at(kstAt(2026, 12, 26, 9), kstAt(2026, 12, 25, 9), end);
      expect(next.thresholdLabel, '밤 포함');
      expect(next.quietFraction, closeTo(2 / 8, 0.001));

      // 외출 중에는 세지 않는다
      final away = at(kstAt(2026, 12, 25, 17), kstAt(2026, 12, 25, 8), end);
      expect((away.quietFraction, away.thresholdLabel), (0, '외출 중'));
    });

    test('외출 전에 이미 간 끊김 알림은 다시 간다고 하지 않는다', () {
      AlertRow alert({String state = 'open', String stage = 'guardian'}) =>
          AlertRow(
            id: 'a1',
            alertNo: 1,
            householdId: 'h1',
            alias: null,
            kind: 'offline',
            stage: stage,
            state: state,
            testMode: false,
            createdAt: kstAt(2026, 12, 25, 11),
          );
      List<(String, String, bool)> steps(
        AlertRow? a,
        LifeSettings s, {
        int hour = 18,
        int minute = 30,
      }) =>
          (presentHome(
                    _household(
                      status: 'offline',
                      lastSeenAt: kstAt(2026, 12, 25, 10),
                    ),
                    now: kstAt(2026, 12, 25, hour, minute),
                    settings: s,
                    alert: a,
                  )
                  as OfflineHome)
              .escalation
              .skip(1)
              .map((e) => (e.label, e.time, e.done))
              .toList();
      final ended = LifeSettings(awayUntil: kstAt(2026, 12, 25, 18));
      expect(steps(alert(state: 'closed'), ended), [
        ('1시간 · 보호자 알림', '11:00', true),
        ('알림을 닫아 기관에는 알리지 않아요', '', false),
      ]);
      expect(steps(alert(), ended).first, ('1시간 · 보호자 알림', '11:00', true));
      expect(steps(alert(), ended).last.$1, '6시간 · 기관에도 표시');
      expect(steps(alert(), ended).last.$3, isFalse);

      // 외출 중에도 이미 간 것은 보인다
      expect(steps(alert(stage: 'agency'), ended, hour: 17), [
        ('1시간 · 보호자 알림', '11:00', true),
        ('6시간 · 기관에도 표시', '표시됨', true),
        ('외출 중이라 새 알림은 쉬어요', '18:00까지', false),
      ]);
      expect(steps(null, ended, hour: 17), [
        ('외출 중이라 보호자·기관 알림은 쉬어요', '18:00까지', false),
      ]);
    });

    test('부재가 끝난 뒤에도 끊겨 있으면 보호자·기관 알림은 끝난 때부터 센다 (B14 6절)', () {
      final now = kstAt(2026, 12, 25, 10);
      OfflineHome off(LifeSettings s) =>
          presentHome(
                _household(
                  status: 'offline',
                  lastSeenAt: kstAt(2026, 12, 23, 9),
                ),
                now: now,
                settings: s,
              )
              as OfflineHome;
      for (final s in [
        // 끝 시각이 지남
        LifeSettings(awayUntil: kstAt(2026, 12, 25, 9, 30)),
        // 앱에서 일찍 끝냄
        LifeSettings(awayEndedAt: kstAt(2026, 12, 25, 9, 30)),
        LifeSettings(
          awayUntil: kstAt(2026, 12, 25, 9, 30),
          awayEndedAt: kstAt(2026, 12, 1, 9),
        ),
      ]) {
        final home = off(s);
        expect(home.escalation.map((e) => (e.time, e.done)).skip(1), [
          ('10:30 예정', false),
          ('15:30 예정', false),
        ]);
        expect(home.escalation.last.label, isNot(contains('알림을 닫아')));
        // 끊긴 시간 자체는 그대로다
        expect(home.offlineLabel, '49:00');
      }
      // 끊기기 전에 끝난 부재는 세는 데 넣지 않는다
      final before = off(LifeSettings(awayEndedAt: kstAt(2026, 12, 20, 9)));
      expect(before.escalation[1].done, isTrue);
    });

    test('활동: 밤 띠와 "밤 포함"은 가구의 주무시는 시간이다', () {
      final now = kstAt(2026, 12, 25, 12, 30);
      final hours = [
        for (var h = 0; h < 12; h++)
          HourRow(
            hour: kstAt(2026, 12, 25, h),
            motion: h >= 9 && h <= 10 ? 0 : 3,
            coveredMin: 60,
          ),
      ];
      final early = LifeSettings(nightFrom: hm(1), nightTo: hm(9, 30));
      final d = presentToday(
        _household(lastSeenAt: now),
        now: now,
        hours: hours,
        settings: early,
      );
      expect((d.nightFrom, d.nightTo), (hm(1), hm(9, 30)));
      // 9~11시에 쉬었고 9시 칸은 9:30까지 밤이다
      expect(d.longestRestRange, '9시 ~ 11시 · 밤 포함');
      final late = presentToday(
        _household(lastSeenAt: now),
        now: now,
        hours: hours,
        settings: LifeSettings(nightFrom: hm(23), nightTo: hm(6)),
      );
      expect(late.longestRestRange, '9시 ~ 11시');
    });
  });

  group('화면', () {
    late _Repo repo;
    setUp(() => repo = _Repo());

    ProviderContainer container({List<Override> more = const []}) =>
        ProviderContainer(
          overrides: [
            lifeSettingsRepositoryProvider.overrideWithValue(repo),
            ...more,
          ],
        );

    testWidgets('설정(C5)에 지금 값을 요약하고 누르면 C6가 열린다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settings,
      );
      expect(find.text('생활 시간'), findsOneWidget);
      expect(find.text('22:00~07:00 · 8시간'), findsOneWidget);
      await tap(tester, find.text('생활 시간'));
      expect(
        find.textContaining('어르신 생활에 맞춰 두면 잘못 울리는 알림이 줄어요.'),
        findsOneWidget,
      );
      expect(find.text('22:00'), findsOneWidget);
      expect(find.text('07:00'), findsOneWidget);
      expect(find.text('아직 바꾸지 않은 기본값이에요.'), findsOneWidget);
    });

    testWidgets('설정(C5)에서 읽지 못하면 그렇다고 하고, 다시 읽으면 값을 보인다', (tester) async {
      repo.fetchError = Exception('offline');
      final c = container();
      await pumpApp(tester, c, signedIn: true, location: Routes.settings);
      expect(find.text('읽지 못함'), findsOneWidget);
      repo.fetchError = null;
      c.invalidate(lifeSettingsProvider(MockHomeRepository.normalId));
      await tester.pumpAndSettle();
      expect(find.text('읽지 못함'), findsNothing);
      expect(find.text('22:00~07:00 · 8시간'), findsOneWidget);
    });

    testWidgets('C6에서 누르는 곳은 48 이상이고 화면 읽기 이름이 있다', (tester) async {
      final semantics = tester.ensureSemantics();
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      for (final part in ['주무시는 시간', '날짜 고르기']) {
        await tester.ensureVisible(find.text(part).first);
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      semantics.dispose();
    });

    testWidgets('외출은 스위치가 아닌 줄의 글을 눌러도 켜고 끄고, 화면 읽기로도 켜짐을 안다', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      final label = find.text('외출·부재 중');
      bool on() => tester.widget<Switch>(find.byType(Switch)).value;
      expect(on(), isFalse);
      await tap(tester, label);
      expect(on(), isTrue);
      expect(
        tester.getSemantics(find.byType(Switch)),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      await tap(tester, label);
      expect(on(), isFalse);
      semantics.dispose();
    });

    testWidgets('C6에서 시각·확인 시작·외출을 바꿔 저장하면 설정 요약이 바뀐다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      // 주무시는 시간 23:00
      await tap(tester, find.text('22:00'));
      await _turn(tester, 'hour-wheel', 23);
      await tap(tester, find.text('이 시각으로 정하기'));
      // 일어나시는 시간 06:30
      await tap(tester, find.text('07:00'));
      await _turn(tester, 'hour-wheel', 6);
      await _turn(tester, 'minute-wheel', 3);
      expect(find.text('06:30'), findsOneWidget); // 시트의 미리 보기
      await tap(tester, find.text('이 시각으로 정하기'));
      expect(find.text('23:00'), findsOneWidget);
      expect(find.text('06:30'), findsOneWidget);

      await tap(tester, find.text('12시간'));

      // 외출을 켜면 가장 짧은 것("오늘 저녁까지", 18시 뒤에는 "내일까지")이 골라진다
      expect(find.text('3일'), findsNothing);
      await tap(tester, find.byType(Switch));
      final now = DateTime.now();
      expect(
        find.text(awayUntilText(AwayChoice.at(now).first.untilFrom(now)!)),
        findsOneWidget,
      );
      await tap(tester, find.text('3일'));
      final until = AwayChoice.threeDays.untilFrom(now)!;
      expect(find.text(awayUntilText(until)), findsOneWidget);

      await tap(tester, find.text('저장'));
      final (id, saved) = repo.saves.single;
      expect(id, MockHomeRepository.normalId);
      expect(
        (saved.nightFrom, saved.nightTo, saved.idleLimitMin, saved.awayUntil),
        (hm(23), hm(6, 30), 720, until),
      );
      expect(find.text('저장했어요. 기기는 다음 소식을 보낼 때 받아요.'), findsOneWidget);
      expect(find.text('23:00~06:30 · 12시간'), findsOneWidget);
      expect(find.text('외출 중'), findsOneWidget);

      // 다시 열면 저장한 값과 바꾼 사람
      await tap(tester, find.text('생활 시간'));
      expect(find.text(awayUntilText(until)), findsOneWidget);
      expect(find.textContaining('보호자5가 '), findsOneWidget);
    });

    testWidgets('고치는 동안 홈의 가구가 바뀌어도 열 때의 가구와 고친 값을 지킨다', (tester) async {
      final home = _ChangingHome();
      final c = container(
        more: [homeRepositoryProvider.overrideWithValue(home)],
      );
      await pumpApp(tester, c, signedIn: true, location: Routes.settingsLife);
      final alias = (await const MockHomeRepository().fetchHome(home.id)).alias;
      await tap(tester, find.text('4시간'));
      home.id = MockHomeRepository.alertId;
      c.invalidate(homeStateProvider);
      await tester.pumpAndSettle();
      expect(find.textContaining('$alias 어르신 생활에 맞춰'), findsOneWidget);
      await tap(tester, find.text('저장'));
      final (id, saved) = repo.saves.single;
      expect(id, MockHomeRepository.normalId);
      expect(saved.idleLimitMin, 240);
    });

    testWidgets('고치는 동안 다른 가족이 바꾼 값은 따르고, 내가 고친 칸은 지킨다', (tester) async {
      final c = container();
      await pumpApp(tester, c, signedIn: true, location: Routes.settingsLife);
      await tap(tester, find.text('4시간'));
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(nightFrom: hm(23), idleLimitMin: 720, awayUntil: until),
      );
      repo.saves.clear();
      c.invalidate(lifeSettingsProvider);
      await tester.pumpAndSettle();
      expect(find.text('23:00'), findsOneWidget);
      expect(find.text(awayUntilText(until)), findsOneWidget);
      await tap(tester, find.text('저장'));
      final saved = repo.saves.single.$2;
      expect(
        (saved.nightFrom, saved.idleLimitMin, saved.awayUntil),
        (hm(23), 240, until),
      );
    });

    testWidgets('내가 끈 외출은 다시 읽어도 꺼져 있다', (tester) async {
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      repo.saves.clear();
      final c = container();
      await pumpApp(tester, c, signedIn: true, location: Routes.settingsLife);
      await tap(tester, find.byType(Switch));
      c.invalidate(lifeSettingsProvider);
      await tester.pumpAndSettle();
      expect(find.text('3일'), findsNothing);
      await tap(tester, find.text('저장'));
      expect(repo.saves.single.$2.awayUntil, isNull);
    });

    testWidgets('저장하는 동안 다른 탭으로 가면 끝나도 그 화면을 바꾸지 않는다', (tester) async {
      repo.saving = Completer<void>();
      final c = container();
      final router = await pumpApp(
        tester,
        c,
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('저장'));
      await tap(tester, find.text('홈'));
      expect(locationOf(router), Routes.home);
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.home);
      expect(find.textContaining('저장했어요.'), findsOneWidget);
    });

    testWidgets('저장하는 동안 열린 알림을 바꾸지 않는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('저장'));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
    });

    testWidgets('고치고 저장하지 않았으면 나가기 전에 묻는다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.text('3일'), findsOneWidget); // 켠 채로 있다
      await tap(tester, find.byTooltip('뒤로'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.settings);
      expect(repo.saves, isEmpty);
    });

    testWidgets('고치고 저장하지 않은 채 하단 탭을 눌러도 묻는다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      // 설정 탭을 다시 누르면 화면이 닫힌다
      await tap(tester, find.text('설정'));
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(locationOf(router), Routes.settingsLife);
      expect(find.text('3일'), findsOneWidget);
      // 다른 탭으로 나가면 고친 값을 버린다 (돌아왔을 때 켜진 것처럼 보이지 않게)
      await tap(tester, find.text('홈'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.home);
      await tap(tester, find.text('설정'));
      expect(locationOf(router), Routes.settingsLife);
      expect(find.text('3일'), findsNothing);
      // 고친 것이 없으면 묻지 않는다
      await tap(tester, find.text('설정'));
      expect(locationOf(router), Routes.settings);
      expect(repo.saves, isEmpty);
    });

    testWidgets('묻는 동안 저장이 끝나면 나가는 대신 결과를 알린다', (tester) async {
      Future<void> askWhileSaving() async {
        repo.saving = Completer<void>();
        await tap(tester, find.text('저장'));
        await tap(tester, find.text('설정'));
        expect(find.text('아직 저장하고 있어요'), findsOneWidget);
        repo.saving!.complete();
        await tester.pumpAndSettle();
      }

      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('4시간'));
      repo.saveError = Exception('offline');
      await askWhileSaving();
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.settingsLife);
      expect(find.textContaining('저장하지 못했어요'), findsWidgets);

      repo.saveError = null;
      await askWhileSaving();
      expect(find.textContaining('저장했어요.'), findsNothing);
      await tap(tester, find.text('머무르기'));
      expect(find.textContaining('저장했어요.'), findsOneWidget);
      expect(locationOf(router), Routes.settings);
      expect(repo.saves.last.$2.idleLimitMin, 240);
    });

    testWidgets('다른 탭에 있을 때 저장하지 못하면 거기서 알린다', (tester) async {
      repo.saving = Completer<void>();
      repo.saveError = Exception('offline');
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('저장'));
      await tap(tester, find.text('홈'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.home);
      expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
    });

    testWidgets('외출을 켰다 도로 끈 뒤 남이 켠 외출은 따른다', (tester) async {
      final c = container();
      await pumpApp(tester, c, signedIn: true, location: Routes.settingsLife);
      await tap(tester, find.byType(Switch));
      await tap(tester, find.byType(Switch));
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: until),
      );
      c.invalidate(lifeSettingsProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      final saved = repo.saves.last.$2;
      expect((saved.idleLimitMin, saved.awayUntil), (240, until));
    });

    testWidgets('18시가 지나면 "오늘 저녁까지"가 없고 "내일까지"가 골라진다', (tester) async {
      final today = kstDayAt(DateTime.now(), minute: 0);
      var now = today.add(const Duration(hours: 17, minutes: 59));
      await pumpApp(
        tester,
        container(
          more: [lifeSettingsClockProvider.overrideWithValue(() => now)],
        ),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      expect(find.text('오늘 저녁까지'), findsOneWidget);
      // 화면을 켜 둔 사이 18시가 지났다
      now = today.add(const Duration(hours: 18));
      await tap(tester, find.text('오늘 저녁까지'));
      expect(find.text('오늘 저녁까지'), findsNothing);
      final tomorrow = today.add(const Duration(days: 1, hours: 18));
      expect(find.text(awayUntilText(tomorrow)), findsOneWidget);
      await tap(tester, find.byType(Switch));
      await tap(tester, find.byType(Switch));
      expect(find.text(awayUntilText(tomorrow)), findsOneWidget);
    });

    testWidgets('고치지 않은 외출이 방금 끝났어도 다른 값을 저장한다', (tester) async {
      var now = DateTime.now();
      final end = now.add(const Duration(hours: 1));
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: end),
      );
      await pumpApp(
        tester,
        container(
          more: [lifeSettingsClockProvider.overrideWithValue(() => now)],
        ),
        signedIn: true,
        location: Routes.settingsLife,
      );
      expect(find.text('3일'), findsOneWidget); // 외출 중으로 열렸다
      now = end.add(const Duration(seconds: 20));
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      final saved = repo.saves.last.$2;
      expect((saved.idleLimitMin, saved.awayUntil), (240, null));
    });

    testWidgets('답은 오지 않았지만 저장됐으면 못 했다는 글을 지운다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('4시간'));
      repo.saveError = Exception('offline');
      await tap(tester, find.text('저장'));
      expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      repo.saveError = null;
      repo.lostReply = true;
      await tap(tester, find.text('저장'));
      expect(find.textContaining('저장하지 못했어요'), findsNothing);
      await tap(tester, find.byTooltip('뒤로'));
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('다른 가족이 켠 외출은 1분 안에 홈에 보인다', (tester) async {
      await pumpApp(tester, container(), signedIn: true, location: Routes.home);
      expect(find.textContaining('외출 중 ·'), findsNothing);
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('외출 중 ·'), findsOneWidget);
    });

    testWidgets('고치지 않았거나 되돌렸으면 묻지 않고 나간다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('8시간'));
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('저장하는 동안에는 고칠 수 없고, 나가려 하면 묻는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      await tap(tester, find.byType(Switch));
      expect(find.text('3일'), findsNothing);
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('아직 저장하고 있어요'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.settings);
      expect(repo.saves.single.$2.idleLimitMin, 240);
    });

    testWidgets('확인 중 홈의 "외출 중이에요"는 그 집의 생활 시간을 연다', (tester) async {
      final home = _ChangingHome();
      final c = container(
        more: [homeRepositoryProvider.overrideWithValue(home)],
      );
      // 설정 탭에 다른 집의 C6가 열려 있어도 이어 쓰지 않는다
      await pumpApp(tester, c, signedIn: true, location: Routes.settings);
      await tap(tester, find.text('생활 시간'));
      await tap(tester, find.text('홈'));
      home.id = MockHomeRepository.checkingId;
      c.invalidate(homeStateProvider);
      await tester.pumpAndSettle();
      final alias = (await const MockHomeRepository().fetchHome(home.id)).alias;
      await tap(tester, find.text('외출 중이에요'));
      expect(find.textContaining('$alias 어르신 생활에 맞춰'), findsOneWidget);
      await tap(tester, find.byType(Switch));
      // 앞 가구의 화면이 닫히면서 새 화면의 물음을 지우지 않는다
      await tap(tester, find.text('홈'));
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      await tap(tester, find.text('저장'));
      final (id, saved) = repo.saves.single;
      expect(id, MockHomeRepository.checkingId);
      expect(saved.awayUntil, isNotNull);

      // 이미 시작한 확인은 계속된다고 알린다
      await goTo(tester, c, Routes.home);
      expect(find.textContaining('이미 여쭤보기 시작한 확인은 끝까지 해요'), findsOneWidget);
      expect(find.textContaining('이 동안은 여쭤보지 않고'), findsNothing);
    });

    testWidgets('저장하지 못한 채 홈에서 같은 집을 다시 열면 묻지 않고, 다른 집이면 묻는다', (tester) async {
      final home = _ChangingHome()..id = MockHomeRepository.checkingId;
      final c = container(
        more: [homeRepositoryProvider.overrideWithValue(home)],
      );
      final router = await pumpApp(
        tester,
        c,
        signedIn: true,
        location: Routes.home,
      );
      repo.saveError = Exception('offline');
      // 저장하는 동안 홈으로 갔고 저장은 실패한다
      Future<void> failBehindHome() async {
        repo.saving = Completer<void>();
        await tap(tester, find.text('저장'));
        await tap(tester, find.text('홈'));
        repo.saving!.complete();
        await tester.pumpAndSettle();
        expect(locationOf(router), Routes.home);
      }

      await tap(tester, find.text('외출 중이에요'));
      await tap(tester, find.text('4시간'));
      await failBehindHome();

      await tap(tester, find.text('외출 중이에요'));
      expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
      expect(locationOf(router), Routes.settingsLife);
      // 고치던 값이 그대로 있어 다시 저장할 수 있다
      await failBehindHome();
      expect(repo.saves.length, 2);
      expect(repo.saves.last.$2.idleLimitMin, 240);

      unawaited(
        openInSettings(
          tester.element(find.text('외출 중이에요')),
          Routes.settingsLife,
          extra: const RegisteredHousehold(householdId: 'h9', alias: '월계동 C'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
    });

    testWidgets('저장하는 동안 홈에서 같은 집을 다시 열면 저장이 끝나도 머물러 외출을 켤 수 있다', (tester) async {
      final home = _ChangingHome()..id = MockHomeRepository.checkingId;
      final router = await pumpApp(
        tester,
        container(more: [homeRepositoryProvider.overrideWithValue(home)]),
        signedIn: true,
        location: Routes.home,
      );
      await tap(tester, find.text('외출 중이에요'));
      await tap(tester, find.text('4시간'));
      repo.saving = Completer<void>();
      await tap(tester, find.text('저장'));
      await tap(tester, find.text('홈'));
      await tap(tester, find.text('외출 중이에요'));
      expect(find.text('아직 저장하고 있어요'), findsNothing);
      expect(find.text('저장하고 있어요'), findsOneWidget);
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('저장했어요.'), findsOneWidget);
      expect(locationOf(router), Routes.settingsLife);

      // 다음 저장은 전처럼 끝나면 설정으로 간다
      repo.saving = null;
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('저장'));
      final saved = repo.saves.last.$2;
      expect((saved.idleLimitMin, saved.awayUntil != null), (240, true));
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('저장하는 동안 다시 연 뒤 나가기로 했으면 저장이 끝난 뒤에도 나간다', (tester) async {
      final home = _ChangingHome()..id = MockHomeRepository.checkingId;
      final router = await pumpApp(
        tester,
        container(more: [homeRepositoryProvider.overrideWithValue(home)]),
        signedIn: true,
        location: Routes.home,
      );
      await tap(tester, find.text('외출 중이에요'));
      await tap(tester, find.text('4시간'));
      repo.saving = Completer<void>();
      await tap(tester, find.text('저장'));
      await tap(tester, find.text('홈'));
      await tap(tester, find.text('외출 중이에요'));
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('아직 저장하고 있어요'), findsOneWidget);
      repo.saving!.complete();
      await tester.pumpAndSettle();
      await tap(tester, find.text('나가기'));
      expect(find.textContaining('저장했어요.'), findsOneWidget);
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('끊김 홈에도 외출 줄을 보인다', (tester) async {
      await repo.save(
        MockHomeRepository.offlineId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      await pumpApp(
        tester,
        container(
          more: [
            homeRepositoryProvider.overrideWithValue(
              const _FixedHome(MockHomeRepository.offlineId),
            ),
          ],
        ),
        signedIn: true,
        location: Routes.home,
      );
      expect(find.textContaining('외출 중 ·'), findsOneWidget);
      // 끊긴 기기의 비상 버튼은 바로 알리지 못한다
      expect(find.textContaining('비상 버튼은 그대로예요'), findsNothing);
      expect(find.textContaining('비상 버튼을 눌러도 바로 알려 드리지 못해요'), findsOneWidget);
    });

    testWidgets('여러 집을 맡으면 홈에 보이지 않는 집의 외출도 설정에서 끈다', (tester) async {
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save('h9', LifeSettings(idleLimitMin: 240, awayUntil: until));
      final c = container(
        more: [settingsRepositoryProvider.overrideWithValue(_TwoHomes())],
      );
      await pumpApp(
        tester,
        c,
        signedIn: true,
        location: Routes.settings,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('생활 시간'), findsNWidgets(2));
      expect(find.text('외출 중'), findsOneWidget);
      await tap(tester, find.text('월계동 C').last);
      expect(find.textContaining('월계동 C 어르신 생활에 맞춰'), findsOneWidget);
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('저장'));
      final (id, saved) = repo.saves.last;
      expect((id, saved.awayUntil, saved.idleLimitMin), ('h9', null, 240));
      expect(find.text('외출 중'), findsNothing);
    });

    testWidgets('저장할 때 화면이 아직 받지 못한 남의 변경을 지킨다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(nightFrom: hm(23), awayUntil: until),
      );
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      final saved = repo.saves.last.$2;
      expect(
        (saved.idleLimitMin, saved.nightFrom, saved.awayUntil),
        (240, hm(23), until),
      );
    });

    testWidgets('위에 알림이 열려 있어도 하단 탭으로 닫기 전에 묻는다', (tester) async {
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      await tap(tester, find.text('설정'));
      expect(find.text('저장하지 않고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      await tap(tester, find.text('설정'));
      await tap(tester, find.text('나가기'));
      expect(find.byType(AlertDetailScreen), findsNothing);
      expect(find.text('가구 · 기기'), findsOneWidget);
    });

    testWidgets('묻는 창이 답 없이 닫히면 저장이 끝나도 화면을 바꾸지 않는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      await tap(tester, find.byTooltip('뒤로'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      // 알림을 누르면 창을 닫고 상세를 연다 (app.dart)
      Navigator.of(
        tester.element(find.text('아직 저장하고 있어요')),
      ).popUntil((r) => r is! PopupRoute);
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      expect(find.textContaining('저장했어요.'), findsOneWidget);
    });

    testWidgets('저장하고 다른 탭에 갔다 와도 저장하지 않았다고 묻지 않는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('4시간'));
      await tap(tester, find.text('저장'));
      await tap(tester, find.text('알림'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      repo.fetchError = Exception('offline'); // 돌아와도 새 값을 받지 못한다
      await tap(tester, find.text('설정'));
      await tester.binding.handlePopRoute(); // 화면의 뒤로는 안내가 잠깐 덮는다
      await tester.pumpAndSettle();
      expect(find.text('저장하지 않고 나갈까요?'), findsNothing);
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('부재 끝내기는 방금 남이 바꾼 값을 지키고, 실패하면 까닭을 알린다', (tester) async {
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: until),
      );
      await pumpApp(tester, container(), signedIn: true, location: Routes.home);
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(nightFrom: hm(23), awayUntil: until),
      );
      repo.saves.clear();
      repo.saveError = Exception('offline');
      await tap(tester, find.text('집에 오셨어요 · 부재 끝내기'));
      expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      expect(find.textContaining('외출 중 ·'), findsOneWidget);
      repo.saveError = null;
      await tap(tester, find.text('집에 오셨어요 · 부재 끝내기'));
      final saved = repo.saves.last.$2;
      expect((saved.awayUntil, saved.nightFrom), (null, hm(23)));
    });

    testWidgets('작은 폰(320×568)에서 글자 2배여도 C6가 넘치지 않는다', (tester) async {
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      final c = container();
      await pumpApp(tester, c, signedIn: true, textScale: 2);
      tester.view.physicalSize = const Size(320, 568);
      await goTo(tester, c, Routes.settingsLife);
      expect(find.text('날짜 고르기'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('날짜 고르기'));
      expect(find.text('이때까지 외출'), findsOneWidget);
      expect(
        tester.getRect(find.text('이때까지 외출')).bottom,
        lessThanOrEqualTo(568),
      );
      expect(tester.takeException(), isNull);
      await goTo(tester, c, Routes.home);
      expect(find.textContaining('외출 중 ·'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('가족 음성의 "언제 들려주나요?"도 가구의 값을 따른다', (tester) async {
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(nightTo: hm(6, 30), idleLimitMin: 720),
      );
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.voice,
      );
      expect(find.text('낮에 12시간 움직임이 없을 때'), findsOneWidget);
      expect(find.textContaining('아침 6시 30분부터 다시 세요'), findsOneWidget);
    });

    testWidgets('날짜 고르기는 30일 안의 날짜와 시각을 고른다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.byType(Switch));
      await tap(tester, find.text('날짜 고르기'));
      expect(find.text('언제까지 외출하세요?'), findsOneWidget);
      await _turn(tester, 'day-wheel', 2);
      await _turn(tester, 'hour-wheel', 9);
      await _turn(tester, 'minute-wheel', 3);
      final now = DateTime.now();
      final until = kstDayAt(now, days: 2, minute: hm(9, 30));
      expect(find.text(awayUntilText(until)), findsOneWidget);
      await tap(tester, find.text('이때까지 외출'));
      expect(find.text(awayUntilText(until)), findsOneWidget);
      await tap(tester, find.text('저장'));
      expect(repo.saves.single.$2.awayUntil, until);
    });

    testWidgets('주무시는 시간이 3시간보다 짧으면 저장하지 않고 까닭을 보인다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('07:00'));
      await _turn(tester, 'hour-wheel', 0);
      await tap(tester, find.text('이 시각으로 정하기'));
      const message = '주무시는 시간은 3시간에서 14시간 사이로 정해 주세요. 지금은 2시간이에요.';
      expect(find.text(message), findsOneWidget);
      await tap(tester, find.text('저장'));
      expect(repo.saves, isEmpty);
      expect(find.text(message), findsNWidgets(2)); // 화면 + 위쪽 안내
    });

    testWidgets('주무시는 시간 12시간에 확인 12시간이면 저장하지 않고 까닭을 보인다', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      // 주무시는 시간 19:00 (19:00~07:00, 12시간)
      await tap(tester, find.text('22:00'));
      await _turn(tester, 'hour-wheel', 19);
      await tap(tester, find.text('이 시각으로 정하기'));
      const message =
          '주무시는 시간이 12시간이라 확인 시작 12시간이면 깨어 계신 동안 여쭤보지 못해요. 더 짧게 골라 주세요.';
      expect(find.text(message), findsNothing);
      await tap(tester, find.text('12시간'));
      expect(find.text(message), findsOneWidget);
      await tap(tester, find.text('저장'));
      expect(repo.saves, isEmpty);
      expect(find.text(message), findsNWidgets(2)); // 화면 + 위쪽 안내

      // 8시간으로 줄이면 까닭이 사라지고 저장된다
      await closeMessage(tester);
      await tap(tester, find.text('8시간'));
      expect(find.text(message), findsNothing);
      await tap(tester, find.text('저장'));
      expect(repo.saves.single.$2.idleLimitMin, 480);
    });

    testWidgets('외출을 끄고 저장하면 부재 없음으로 저장한다', (tester) async {
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      repo.saves.clear();
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      expect(find.text('3일'), findsOneWidget);
      await tap(tester, find.byType(Switch));
      expect(find.text('3일'), findsNothing);
      await tap(tester, find.text('저장'));
      expect(repo.saves.single.$2.awayUntil, isNull);
    });

    testWidgets('저장에 실패하면 남아서 까닭을 보이고 다시 누를 수 있다', (tester) async {
      repo.saveError = const LifeSettingsException('이 가구의 보호자나 담당자만 바꿀 수 있어요.');
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      await tap(tester, find.text('6시간'));
      await tap(tester, find.text('저장'));
      expect(find.text('이 가구의 보호자나 담당자만 바꿀 수 있어요.'), findsOneWidget);
      expect(
        find.textContaining('어르신 생활에 맞춰 두면 잘못 울리는 알림이 줄어요.'),
        findsOneWidget,
      );
      repo.saveError = null;
      await tap(tester, find.text('저장'));
      expect(repo.saves.length, 2);
      expect(find.text('6시간'), findsNothing); // 설정으로 돌아갔다
    });

    testWidgets('서버에 아직 없으면 기본값을 읽기 전용으로 보이고 저장은 준비 중이다', (tester) async {
      repo = _Repo(notReady: true);
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.settingsLife,
      );
      expect(find.text('22:00'), findsOneWidget);
      expect(find.text('아직 서버에 준비되지 않아 기본값을 보여 드려요.'), findsOneWidget);
      await tap(tester, find.text('22:00'));
      expect(find.byType(CupertinoPicker), findsNothing);
      await tap(tester, find.text('4시간'));
      await tap(tester, find.byType(Switch));
      expect(find.text('3일'), findsNothing);
      await tap(tester, find.text('저장'));
      expect(find.text('아직 준비 중인 기능이에요.'), findsOneWidget);
      expect(repo.saves, isEmpty);
    });

    testWidgets('외출 중이면 홈에 B13 줄을 보이고, 집에 오셨어요로 끝낸다', (tester) async {
      final until = AwayChoice.threeDays.untilFrom(DateTime.now())!;
      await repo.save(
        MockHomeRepository.normalId,
        LifeSettings(nightFrom: hm(23), awayUntil: until),
      );
      repo.saves.clear();
      await pumpApp(tester, container(), signedIn: true, location: Routes.home);
      expect(find.text('외출 중 · ${awayUntilText(until)}'), findsOneWidget);
      expect(
        find.text('이 동안은 여쭤보지 않고 끊김 알림도 쉬어요. 비상 버튼은 그대로예요.'),
        findsOneWidget,
      );
      await tap(tester, find.text('집에 오셨어요 · 부재 끝내기'));
      final (_, saved) = repo.saves.single;
      // 외출만 끝내고 다른 값은 그대로
      expect((saved.awayUntil, saved.nightFrom), (null, hm(23)));
      expect(find.textContaining('외출 중 ·'), findsNothing);
      expect(find.textContaining('부재를 끝냈어요'), findsOneWidget);
    });

    testWidgets('알림 중인 홈에는 외출 줄을 두지 않는다', (tester) async {
      await repo.save(
        MockHomeRepository.alertId,
        LifeSettings(awayUntil: AwayChoice.threeDays.untilFrom(DateTime.now())),
      );
      await pumpApp(
        tester,
        container(
          more: [
            homeRepositoryProvider.overrideWithValue(
              const _FixedHome(MockHomeRepository.alertId),
            ),
          ],
        ),
        signedIn: true,
        location: Routes.home,
      );
      expect(find.text('대답 없음'), findsWidgets);
      expect(find.textContaining('외출 중 ·'), findsNothing);
    });

    testWidgets('활동 탭의 밤 띠 범례는 가구의 주무시는 시간이다', (tester) async {
      final base = await const MockActivityRepository().fetchToday(null);
      await pumpApp(
        tester,
        container(
          more: [
            activityRepositoryProvider.overrideWithValue(
              _Activity(
                TodayActivity(
                  alias: base.alias,
                  motionCount: base.motionCount,
                  motionCompare: base.motionCompare,
                  longestRest: base.longestRest,
                  longestRestRange: base.longestRestRange,
                  statusBadge: base.statusBadge,
                  hourlyMotion: base.hourlyMotion,
                  temperatures: base.temperatures,
                  humidities: base.humidities,
                  temperatureNow: base.temperatureNow,
                  humidityNow: base.humidityNow,
                  nightFrom: hm(23),
                  nightTo: hm(6, 30),
                ),
              ),
            ),
          ],
        ),
        signedIn: true,
        location: Routes.activity,
      );
      expect(find.text('주무시는 시간 23:00~06:30'), findsOneWidget);
      final bands = tester
          .widgetList<AppBarChart>(find.byType(AppBarChart))
          .expand((c) => c.bands)
          .map((b) => (b.from, b.to));
      expect(bands, [(0, 6.5), (23, 24)]);
      expect(find.textContaining('22~7시'), findsNothing);
    });

    testWidgets('정하지 않은 가구의 활동 탭은 기본 22~7시', (tester) async {
      await pumpApp(
        tester,
        container(),
        signedIn: true,
        location: Routes.activity,
      );
      expect(find.text('주무시는 시간 22~7시'), findsOneWidget);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('글자 $scale배: 외출을 켠 C6·시트·외출 중 홈이 넘치지 않는다', (tester) async {
        await repo.save(
          MockHomeRepository.normalId,
          LifeSettings(
            nightFrom: hm(23),
            nightTo: hm(6, 30),
            idleLimitMin: 720,
            awayUntil: DateTime.now().add(const Duration(days: 20)),
          ),
        );
        final c = container();
        await pumpApp(
          tester,
          c,
          signedIn: true,
          location: Routes.home,
          textScale: scale,
        );
        expect(find.textContaining('외출 중 ·'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await goTo(tester, c, Routes.settings);
        expect(find.text('외출 중'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tap(tester, find.text('생활 시간'));
        expect(find.text('날짜 고르기'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tap(tester, find.text('날짜 고르기'));
        expect(find.text('언제까지 외출하세요?'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(10, 10)); // 시트 닫기
        await tester.pumpAndSettle();

        await tap(tester, find.text('23:00'));
        expect(find.text('이 시각으로 정하기'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
