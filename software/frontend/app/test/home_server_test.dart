// 홈(F3) 서버 연결: 가구 상태 → 화면 글자, 요청 모양, 가구 없음 안내, 1분마다 다시 읽기
import 'dart:async';
import 'dart:convert';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/server_read.dart';
import 'package:anbu_guardian/features/alerts/data/alert_rows.dart';
import 'package:anbu_guardian/features/auth/presentation/auth_providers.dart';
import 'package:anbu_guardian/features/home/data/home_presenter.dart';
import 'package:anbu_guardian/features/home/data/home_rows.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/data/supabase_home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_repository.dart';
import 'package:anbu_guardian/features/home/domain/home_state.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:flutter/material.dart';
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
  DateTime? envAt,
  bool noRecords = false,
  String? openAlertStage,
  DateTime? openAlertOccurredAt,
}) => HouseholdRow(
  householdId: id,
  alias: '하계동 E',
  status: status,
  statusRank: 5,
  statusAt: statusAt ?? kstAt(20, 9, 59),
  openAlertId: openAlertId,
  openAlertCount: openAlertCount,
  openAlertStage: openAlertStage,
  openAlertOccurredAt: openAlertOccurredAt,
  deviceId: deviceId,
  lastSeenAt: noRecords ? null : lastSeenAt ?? kstAt(20, 9, 59),
  lastMotionAt: noRecords ? null : lastMotionAt ?? kstAt(20, 9, 58),
  envAt: envAt,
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

    // 저녁에는 8시간이 차기 전에 밤이 된다
    expect(at(21, kstAt(20, 17, 0)).quietNote, '밤 10시부터 쉬고 아침 7시부터 다시 세요');
    // 8시간이 지났는데 정상이면 확인을 시작한다고 약속하지 않는다
    expect(at(18, kstAt(20, 9, 0)).quietNote, '8시간이 지났어요. 전화로 확인해 보세요');

    final day = at(14, kstAt(20, 10, 0));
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
          envAt: kstAt(19, 9, 0),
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

  group('서버와 기기가 만들 수 있는 상태마다 홈의 글이 사실과 맞다', () {
    /// 화면에 나오는 글자 전부
    String textOf(HomeState s) => [
      s.alias,
      s.deviceLabel,
      ...switch (s) {
        NormalHome() => [
          s.checkedAt,
          s.quietLabel,
          s.thresholdLabel,
          s.quietNote,
          s.lastMotionText,
          s.lastSeenText,
          s.env.temperatureLabel,
          s.env.humidityLabel,
          s.env.staleLabel ?? '',
          s.motionNote,
          s.insight,
        ],
        CheckingHome() => [
          s.elapsedLabel,
          s.elapsedCaption,
          s.headline,
          s.sinceText,
          s.note,
          s.motionNote,
          s.quietBadge,
          for (final a in s.attempts) ...[a.title, a.result],
        ],
        OfflineHome() => [
          s.offlineLabel,
          s.sinceText,
          s.note,
          for (final e in s.escalation) ...[e.label, e.time],
          s.lastRecord.timeLabel,
          s.lastRecord.envText,
        ],
        AlertHome() => [s.title, s.time, s.description, s.progressText],
      },
    ].join('\n');

    const kinds = {
      'emergency': ['emergency'],
      'alert': ['no_response', 'temp_high', 'temp_low'],
      'offline': [null],
      'checking': [null],
      'normal': [null],
    };
    for (final MapEntry(key: status, value: ks) in kinds.entries) {
      for (final kind in ks) {
        test('$status ${kind ?? ''}', () {
          for (final hourNow in [0, 6, 7, 12, 21, 22]) {
            final at = kstAt(20, hourNow, 30);
            DateTime before(Duration d) => at.subtract(d);
            for (final seen in [
              if (status != 'offline') const Duration(seconds: 30),
              if (status != 'normal' && status != 'checking')
                const Duration(hours: 7),
            ]) {
              for (final motion in [
                null,
                seen,
                seen + const Duration(hours: 9),
              ]) {
                for (final staff in [0, 1]) {
                  for (final testMode in [false, true]) {
                    final home = presentHome(
                      household(
                        status: status,
                        staffCount: staff,
                        openAlertId: kind == null ? null : 'a1',
                        openAlertCount: kind == null ? 0 : 1,
                        statusAt: before(const Duration(minutes: 1)),
                        lastSeenAt: before(seen),
                        lastMotionAt: motion == null
                            ? before(const Duration(days: 3))
                            : before(motion),
                        envAt: before(seen),
                        noRecords: status == 'offline' && motion == null,
                        checkStartedAt: status == 'checking'
                            ? before(const Duration(minutes: 6))
                            : null,
                      ),
                      now: at,
                      testMode: testMode,
                      askTimes: [
                        if (status == 'checking') ...[
                          before(const Duration(minutes: 6)),
                          before(const Duration(minutes: 1)),
                        ],
                      ],
                      alert: kind == null
                          ? null
                          : AlertRow(
                              id: 'a1',
                              alertNo: 1,
                              householdId: 'h1',
                              alias: null,
                              kind: kind,
                              stage: kind == 'emergency'
                                  ? 'agency'
                                  : 'guardian',
                              state: 'open',
                              testMode: testMode,
                              createdAt: before(const Duration(minutes: 5)),
                            ),
                    );
                    final text = textOf(home);
                    final why =
                        '$status $kind $hourNow시 seen=$seen motion=$motion '
                        'staff=$staff test=$testMode\n$text';
                    expect(home.status.name, status, reason: why);
                    expect(text, isNot(contains('null')), reason: why);
                    expect(text, isNot(contains('-1')), reason: why);
                    if (staff == 0) {
                      expect(text, contains('기관에 연결되지'), reason: why);
                      expect(text, isNot(contains('기관에도')), reason: why);
                    }
                    if (seen > offlineShown) {
                      expect(
                        text,
                        anyOf(contains('끊김'), contains('소식')),
                        reason: why,
                      );
                    }
                    if (home is NormalHome) {
                      expect(home.quietFraction, inInclusiveRange(0, 1));
                      expect(home.todayMotion, hasLength(hourNow + 1));
                      final promises = text.contains('8시간이 되면 확인을 시작해요');
                      if (testMode || hourNow < 7 || hourNow >= 22) {
                        expect(promises, isFalse, reason: why);
                      }
                      if (home.quietFraction == 1) {
                        expect(promises, isFalse, reason: why);
                      }
                    }
                    if (home is AlertHome && testMode) {
                      expect(home.title, startsWith('[시험]'), reason: why);
                    }
                  }
                }
              }
            }
          }
        });
      }
    }
  });

  group('끊김 단계는 서버의 알림을 따른다 (B5)', () {
    OfflineHome off({
      required DateTime seen,
      int open = 1,
      String stage = 'guardian',
      DateTime? installedAt,
    }) =>
        presentHome(
              household(
                status: 'offline',
                lastSeenAt: seen,
                openAlertCount: open,
                openAlertStage: open == 0 ? null : stage,
                openAlertOccurredAt: open == 0 ? null : seen,
              ),
              now: now,
              installedAt: installedAt,
            )
            as OfflineHome;

    test('알림을 닫았으면 기관에 알린다고 하지 않는다', () {
      for (final seen in [kstAt(20, 8, 0), kstAt(20, 1, 0)]) {
        final last = off(seen: seen, open: 0).escalation.last;
        expect(last.label, '알림을 닫아 기관에는 알리지 않아요');
        expect(last.done, isFalse);
      }
    });

    test('방문을 요청해 먼저 기관으로 갔으면 표시됐다고 한다', () {
      final last = off(seen: kstAt(20, 8, 0), stage: 'agency').escalation.last;
      expect((last.time, last.done), ('표시됨', true));
    });

    test('이 가구에 연결하기 전의 소식으로 단계를 세지 않는다', () {
      final home = off(
        seen: kstAt(15, 10, 0),
        open: 0,
        installedAt: kstAt(20, 9, 45),
      );
      expect(home.title, '아직 수신 없음');
      expect(home.sinceText, '09:45에 연결한 뒤 기기 소식이 없어요');
      expect(home.escalation.map((s) => s.done), [true, false, false]);
      expect(home.escalation[1].time, '10:45 예정');
    });
  });

  test('온도 알림 뒤에 정상 온도를 받았으면 함께 보인다', () {
    final home =
        presentHome(
              HouseholdRow(
                householdId: 'h1',
                alias: '하계동 E',
                status: 'alert',
                statusRank: 2,
                openAlertId: 'a1',
                lastSeenAt: kstAt(20, 9, 59),
                tempC: 22,
                envAt: kstAt(20, 9, 59),
              ),
              now: now,
              alert: AlertRow(
                id: 'a1',
                alertNo: 1,
                householdId: 'h1',
                alias: null,
                kind: 'temp_low',
                stage: 'guardian',
                state: 'open',
                testMode: false,
                createdAt: kstAt(20, 6, 0),
              ),
            )
            as AlertHome;
    expect(home.description, isNot(contains('이어지고 있어요')));
    expect(home.description, endsWith('09:59에 잰 온도는 22.0°C예요.'));
  });

  test('시험 모드는 확인 중과 끊김에서도 알린다 (I3 7절)', () {
    for (final status in ['checking', 'offline']) {
      final home = presentHome(
        household(status: status),
        now: now,
        testMode: true,
      );
      expect(home.deviceLabel, 'anbu-005 · 09:59 기준 · 시험 모드');
    }
  });

  test('움직임이 0회인 것, 집계 전, 등록 전을 기록 없음과 가른다', () {
    final still =
        presentHome(
              household(),
              now: now,
              hours: [for (var i = 0; i < 10; i++) hour(20, i, 0)],
            )
            as NormalHome;
    expect(still.insight, '오늘 기록된 시간에는 움직임이 없었어요');
    // 지금 시간(10시)의 행이 아직 없어도 기록 없음이라고 하지 않는다
    expect(still.motionNote, '시간별 감지 횟수');

    final installed =
        presentHome(household(), now: now, installedAt: kstAt(20, 8, 0))
            as NormalHome;
    expect(installed.motionNote, contains('등록 전'));

    final pending =
        presentHome(
              household(status: 'checking'),
              now: now,
              activityPending: true,
            )
            as CheckingHome;
    expect(pending.motionNote, contains('집계 전'));
  });

  testWidgets('기기가 없으면 "연결 끊김"이라고 하지 않는다 (I3 10절 11번)', (tester) async {
    final state = presentHome(
      const HouseholdRow(
        householdId: 'h1',
        alias: '하계동 E',
        status: 'offline',
        statusRank: 3,
      ),
      now: now,
    );
    await pumpApp(
      tester,
      ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(_Fixed(state))],
      ),
      signedIn: true,
      location: Routes.home,
    );
    expect(find.text('기기 없음'), findsOneWidget);
    expect(find.text('연결 끊김'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('여쭤보는 중에 움직임이 있었으면 그렇게 보인다', () {
    final home =
        presentHome(
              household(
                status: 'checking',
                checkStartedAt: kstAt(20, 9, 50),
                lastMotionAt: kstAt(20, 9, 53),
              ),
              now: now,
            )
            as CheckingHome;
    expect(home.sinceText, '여쭤보는 중 09:53에 움직임이 있었어요');
  });

  test('오래된 온습도는 언제 값인지 보인다', () {
    NormalHome at(DateTime envAt) =>
        presentHome(household(envAt: envAt), now: now) as NormalHome;
    expect(at(kstAt(20, 9, 59)).env.staleLabel, isNull);
    expect(at(kstAt(20, 6, 10)).env.staleLabel, '06:10 값');
  });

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

  test('누군가 확인한 알림이면 B9 "확인했어요"를 끈다', () {
    AlertHome present(String state) =>
        presentHome(
              household(status: 'emergency', openAlertId: 'a1'),
              now: now,
              alert: AlertRow(
                id: 'a1',
                alertNo: 1,
                householdId: 'h1',
                alias: null,
                kind: 'emergency',
                stage: 'guardian',
                state: state,
                testMode: false,
                createdAt: kstAt(20, 9, 59),
                actions: const [],
              ),
            )
            as AlertHome;
    expect(present('open').acknowledged, isFalse);
    expect(present('acknowledged').acknowledged, isTrue);
    expect(present('visit_requested').acknowledged, isTrue);
    expect(
      (presentHome(household(status: 'emergency'), now: now) as AlertHome)
          .acknowledged,
      isFalse,
    );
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
      // 기록이 없는 시간은 비워 선을 끊는다 (A1 설계 5.3절)
      expect(home.env.temperatures, hasLength(11));
      expect(home.env.temperatures[0], 22.5);
      expect(home.env.temperatures[3], isNull);
      expect(home.env.temperatures[7], 23.0);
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
                  openAlertCount: 1,
                  openAlertStage: 'guardian',
                  openAlertOccurredAt: kstAt(20, 5, 35),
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
    List<Map<String, Object?>> Function(Uri url)? alerts;
    List<Map<String, Object?>> settings = const [];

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
          if (path.endsWith('/household_settings')) body = settings;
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
            if (alerts case final f?) body = f(req.url);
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

    setUp(() {
      requests = [];
      alerts = null;
      settings = const [];
    });

    group('비상이 두 번 왔을 때', () {
      Map<String, Object?> emergency(String id, String state) => {
        'id': id,
        'alert_no': 1,
        'household_id': 'h2',
        'kind': 'emergency',
        'stage': 'agency',
        'state': state,
        'test_mode': false,
        'occurred_at': null,
        'created_at': '2026-12-20T00:30:00+00:00',
        'alert_actions': [],
      };
      setUp(
        () => households = [
          row('h2', 'emergency', alertId: 'a1')..['open_alert_count'] = 2,
        ],
      );

      test('첫 비상만 확인했으면 확인하지 않은 새 비상을 보인다', () async {
        alerts = (url) => url.queryParameters.containsKey('id')
            ? [emergency('a1', 'acknowledged')]
            : [emergency('a2', 'open')];
        final home = await repo().fetchHome(null) as AlertHome;
        expect(home.alertId, 'a2');
        expect(home.acknowledged, isFalse);
        final q = requests.last.url.queryParameters;
        expect(q['household_id'], 'eq.h2');
        expect(q['kind'], 'eq.emergency');
        expect(q['state'], 'eq.open');
        expect(q['test_mode'], 'eq.false');
        expect(q['limit'], '1');
        expect(
          q['order'],
          'test_mode.asc.nullslast,created_at.desc.nullslast',
        );
      });

      test('모두 확인했으면 대표 알림을 그대로 보인다', () async {
        alerts = (url) => url.queryParameters.containsKey('id')
            ? [emergency('a1', 'acknowledged')]
            : [];
        final home = await repo().fetchHome(null) as AlertHome;
        expect(home.alertId, 'a1');
        expect(home.acknowledged, isTrue);
      });

      test('대표 비상을 아직 확인하지 않았으면 더 읽지 않는다', () async {
        alerts = (_) => [emergency('a1', 'open')];
        final home = await repo().fetchHome(null) as AlertHome;
        expect(home.alertId, 'a1');
        expect(
          requests.where((r) => r.url.path.endsWith('/alerts')),
          hasLength(1),
        );
      });
    });

    test('가구를 고르지 않았으면 가장 급한 가구를 보이고 그 알림을 읽는다', () async {
      households = [row('h2', 'alert', alertId: 'a1'), row('h1', 'normal')];
      final home = await repo().fetchHome(null) as AlertHome;
      expect(home.householdId, 'h2');
      expect(home.alertId, 'a1');
      final q = requests.first.url.queryParameters;
      expect(q['order'], 'status_rank.asc.nullslast,alias.asc.nullslast');
      expect(requests.last.url.path, endsWith('/alerts'));
      expect(requests.last.url.queryParameters['id'], 'eq.a1');
    });

    test('고른 가구가 정상이면 오늘 시간별 활동과 기기 상태를 읽는다', () async {
      households = [row('h2', 'alert', alertId: 'a1'), row('h1', 'normal')];
      final home = await repo().fetchHome('h1');
      expect(home, isA<NormalHome>());
      final paths = requests.map((r) => r.url.path.split('/').last).toList();
      expect(paths, [
        'household_status',
        'device_status',
        'device_assignments',
        'household_settings',
        'hourly_activity',
      ]);
      final assigned = requests[2].url.queryParameters;
      expect(assigned['household_id'], 'eq.h1');
      expect(assigned['valid_to'], 'is.null');
      // 확인 시작·밤·외출은 가구의 생활 시간(F14)
      expect(requests[3].url.queryParameters['household_id'], 'eq.h1');
      final hours = requests[4].url.queryParameters;
      expect(hours['household_id'], 'eq.h1');
      // 오늘 0시(KST)와 24시간 전 가운데 이른 쪽부터
      expect(hours['hour'], 'gte.2026-12-19T01:00:00.000Z');
      expect(
        requests.first.url.queryParameters['select'],
        allOf(contains('staff_count'), contains('sensor_error_at')),
      );
      expect(home.deviceLabel, 'anbu-h1 · 센서 점검 필요 · 아직 기관에 연결되지 않음');
      expect((home as NormalHome).insight, contains('집계 전'));
      final device = requests[1].url.queryParameters;
      expect(device['device_id'], 'eq.anbu-h1');
      expect(device['household_id'], 'eq.h1');
    });

    test('끊긴 뒤 외출이 끼었을 때만 이 끊김의 알림을 읽는다 (닫은 것 포함)', () async {
      households = [
        row('h1', 'offline')..['last_seen_at'] = '2026-12-19T22:00:00.123456+00:00',
      ];
      Iterable<http.Request> reads() =>
          requests.where((r) => r.url.path.endsWith('/alerts'));
      await repo().fetchHome('h1');
      expect(reads(), isEmpty);

      // 07:00 끊김 → 08:00 알림을 닫고 외출 → 09:30에 외출이 끝남, 지금 10:00
      settings = [
        {'away_until': null, 'away_ended_at': '2026-12-20T00:30:00+00:00'},
      ];
      alerts = (_) => [
        {
          'id': 'a9',
          'household_id': 'h1',
          'kind': 'offline',
          'stage': 'guardian',
          'state': 'closed',
          'created_at': '2026-12-19T23:00:00+00:00',
          'alert_actions': [],
        },
      ];
      final home = await repo().fetchHome('h1') as OfflineHome;
      final q = reads().single.url.queryParameters;
      expect(q['household_id'], 'eq.h1');
      expect(q['kind'], 'eq.offline');
      expect(q['occurred_at'], 'eq.2026-12-19T22:00:00.123456Z');
      expect(home.escalation[1].done, isTrue);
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

  testWidgets('다시 읽기가 실패한 순간에도 로딩으로 바뀌지 않고 옛 값이라고 알린다', (tester) async {
    final repo = _Switching();
    await pumpApp(
      tester,
      ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(repo)],
      ),
      signedIn: true,
      location: Routes.home,
    );
    expect(find.textContaining('새로 불러오지 못했어요'), findsNothing);

    repo.error = Exception('network');
    await tester.pump(const Duration(minutes: 1));
    // pumpAndSettle은 재시도가 끝날 때까지 시간을 흘려보내 이 문제를 가린다
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('10:05 기준'), findsOneWidget);
    }
    expect(find.textContaining('새로 불러오지 못했어요'), findsOneWidget);

    repo.error = null;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('새로 불러오지 못했어요'), findsNothing);
  });

  group('작은 폰과 큰 글자에서도 넘치지 않는다', () {
    HomeState worst(String status, {String? kind}) => presentHome(
      household(
        status: status,
        openAlertId: kind == null ? null : 'a1',
        openAlertCount: 2,
        statusAt: kstAt(19, 9, 50),
        lastSeenAt: kstAt(19, 9, 50),
        lastMotionAt: kstAt(20, 9, 58),
        checkStartedAt: status == 'checking' ? kstAt(20, 9, 50) : null,
        staffCount: 0,
        sensorErrorAt: kstAt(20, 9, 0),
        envAt: kstAt(19, 9, 0),
        envSimulated: true,
      ),
      now: now,
      testMode: true,
      hours: [hour(20, 9, 0, covered: 0, testN: 12)],
      askTimes: [kstAt(20, 9, 50), kstAt(20, 9, 55)],
      alert: kind == null
          ? null
          : AlertRow(
              id: 'a1',
              alertNo: 1,
              householdId: 'h1',
              alias: null,
              kind: kind,
              stage: 'agency',
              state: 'acknowledged',
              testMode: true,
              createdAt: kstAt(19, 9, 0),
              actions: [
                ActionRow(
                  actor: 'member',
                  type: 'acknowledged',
                  createdAt: kstAt(19, 9, 5),
                  memberId: 'm1',
                  memberLoaded: true,
                  displayName: '보호자1',
                ),
                ActionRow(
                  actor: 'system',
                  type: 'check_ok_late',
                  createdAt: kstAt(19, 9, 6),
                ),
              ],
            ),
    );
    final states = {
      '정상': worst('normal'),
      '확인 중': worst('checking'),
      '끊김': worst('offline'),
      '비상': worst('emergency', kind: 'emergency'),
      '대답 없음': worst('alert', kind: 'no_response'),
      '온도': worst('alert', kind: 'temp_low'),
    };
    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final MapEntry(key: name, value: state) in states.entries) {
          testWidgets('$name ${size.width.toInt()}×${size.height.toInt()} '
              '글자 $scale배', (tester) async {
            final repo = _Switching()..state = state;
            await pumpApp(
              tester,
              ProviderContainer(
                overrides: [homeRepositoryProvider.overrideWithValue(repo)],
              ),
              signedIn: true,
              location: Routes.home,
              textScale: scale,
            );
            tester.view.physicalSize = size;
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            // 읽기에 실패해 안내 띠가 붙었을 때
            repo.error = Exception('network');
            await tester.pump(const Duration(minutes: 1));
            await tester.pumpAndSettle();
            expect(find.textContaining('새로 불러오지 못했어요'), findsOneWidget);
            expect(tester.takeException(), isNull);
          });
        }
      }
    }
  });

  testWidgets('서버가 대답하지 않으면 기다리다 옛 값이라고 알린다', (tester) async {
    final repo = _Switching();
    await pumpApp(
      tester,
      ProviderContainer(
        overrides: [homeRepositoryProvider.overrideWithValue(repo)],
      ),
      signedIn: true,
      location: Routes.home,
    );
    repo.hang = true;
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(serverTimeout + const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('10:05 기준'), findsOneWidget);
    expect(find.textContaining('새로 불러오지 못했어요'), findsOneWidget);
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

  /// 보일 홈 (없으면 가짜 데이터의 정상 홈)
  HomeState? state;

  /// true면 대답하지 않는다
  bool hang = false;

  @override
  Future<HomeState> fetchHome(String? householdId) async {
    if (hang) return Completer<HomeState>().future;
    if (error case final e?) throw e;
    if (state case final s?) return s;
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
