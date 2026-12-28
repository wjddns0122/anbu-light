// 알림(F4) 서버 연결: 서버 값 → 화면 글자, 요청 모양, 온도·끊김 상세, 처리 실패 안내
import 'dart:convert';

import 'package:anbu_guardian/core/domain/household_status.dart';
import 'package:anbu_guardian/features/alerts/data/alert_presenter.dart';
import 'package:anbu_guardian/features/alerts/data/alert_rows.dart';
import 'package:anbu_guardian/features/alerts/data/supabase_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_repository.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:flutter/widgets.dart';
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

ActionRow member(
  String type,
  DateTime at, {
  String? name = '보호자2',
  String role = 'guardian',
}) => ActionRow(
  actor: 'member',
  type: type,
  createdAt: at,
  memberId: 'm-1',
  memberLoaded: true,
  displayName: name,
  role: role,
);

ActionRow system(String type, DateTime at) =>
    ActionRow(actor: 'system', type: type, createdAt: at);

AlertRow alert({
  String id = 'a1',
  String kind = 'no_response',
  String stage = 'guardian',
  String state = 'open',
  bool testMode = false,
  required DateTime createdAt,
  DateTime? occurredAt,
  DateTime? closedAt,
  String? closeReason,
  DateTime? lastMotionAt,
  DateTime? checkStartedAt,
  List<ActionRow> actions = const [],
}) => AlertRow(
  id: id,
  alertNo: 103,
  householdId: 'h1',
  alias: '중계동 B',
  kind: kind,
  stage: stage,
  state: state,
  testMode: testMode,
  createdAt: createdAt,
  occurredAt: occurredAt,
  closedAt: closedAt,
  closeReason: closeReason,
  lastMotionAt: lastMotionAt,
  checkStartedAt: checkStartedAt,
  actions: actions,
);

void main() {
  group('목록(C1)', () {
    test('열린 알림은 진행 중으로, 최근 30일의 닫힌 알림은 지난 알림으로 보인다', () {
      final list = presentList([
        alert(
          createdAt: kstAt(20, 9, 30),
          state: 'acknowledged',
          actions: [
            system('notified_guardian', kstAt(20, 9, 30)),
            member('acknowledged', kstAt(20, 9, 41)),
          ],
        ),
        alert(
          id: 'a2',
          kind: 'emergency',
          stage: 'agency',
          testMode: true,
          createdAt: kstAt(20, 9, 59),
        ),
        alert(
          id: 'a3',
          kind: 'temp_low',
          state: 'closed',
          createdAt: kstAt(18, 22, 0),
          closedAt: kstAt(18, 22, 23),
          closeReason: 'normal',
        ),
        alert(
          id: 'old',
          state: 'closed',
          createdAt: kstAt(1, 9, 0).subtract(const Duration(days: 40)),
          closedAt: kstAt(1, 9, 5).subtract(const Duration(days: 40)),
          closeReason: 'outing',
        ),
      ], now);

      // 비상이 먼저 (PRD 8장)
      expect(list.ongoing.map((a) => a.id), ['a2', 'a1']);
      expect(list.ongoing[1].time, '09:30');
      expect(list.ongoing[1].statusText, '대답 없음 · 보호자2가 09:41에 확인 · 처리 중');
      expect(list.ongoing[0].alias, '[시험] 중계동 B');
      expect(list.ongoing[0].status, HouseholdStatus.emergency);
      expect(list.ongoing[0].statusText, '비상 버튼 · 기관에도 알림');

      expect(list.past.map((a) => a.id), ['a3']);
      expect(list.past.single.title, '실내 온도 낮음 → 정상');
      expect(list.past.single.subtitle, '중계동 B · 12.18 · 23분 만에 닫음');
      expect(list.past.single.reason, CloseReason.normal);
    });

    test('진행 중 알림은 비상 → 무응답·온도 → 끊김, 같으면 최근 것 먼저', () {
      final list = presentList([
        alert(id: 'off', kind: 'offline', createdAt: kstAt(20, 9, 50)),
        alert(id: 'new', createdAt: kstAt(20, 9, 40)),
        alert(id: 'old', kind: 'temp_low', createdAt: kstAt(20, 8, 0)),
        alert(id: 'sos', kind: 'emergency', createdAt: kstAt(20, 7, 0)),
      ], now);
      expect(list.ongoing.map((a) => a.id), ['sos', 'new', 'old', 'off']);
    });

    test('확인까지 걸린 시간은 보호자의 첫 처리까지이고 시험 알림은 빼고 센다', () {
      final list = presentList([
        alert(
          createdAt: kstAt(20, 9, 30),
          actions: [
            system('notified_guardian', kstAt(20, 9, 30)),
            member('acknowledged', kstAt(20, 9, 41)),
          ],
        ),
        alert(
          id: 'a2',
          createdAt: kstAt(19, 8, 0),
          actions: [member('closed', kstAt(19, 8, 21))],
        ),
        alert(
          id: 'test',
          testMode: true,
          createdAt: kstAt(20, 9, 0),
          actions: [member('acknowledged', kstAt(20, 10, 0))],
        ),
        // 시스템이 닫은 알림은 사람이 처리하지 않았으므로 세지 않는다
        alert(
          id: 'auto',
          createdAt: kstAt(20, 7, 0),
          actions: [system('closed', kstAt(20, 7, 5))],
        ),
        // 담당자 확인은 보호자 확인 시간에 넣지 않는다 (I3 5절)
        alert(
          id: 'staff',
          createdAt: kstAt(20, 6, 0),
          actions: [
            member('acknowledged', kstAt(20, 6, 2), name: '담', role: 'staff'),
          ],
        ),
      ], now);
      expect(list.responseAverage, '평균 16분');
      expect(list.responseBars.length, 30);
      expect(list.responseBars[29], 11); // 오늘
      expect(list.responseBars[28], 21); // 어제
      expect(list.responseBars.whereType<double>().length, 2);
    });

    test('기록이 없으면 "기록 없음"', () {
      expect(presentList([], now).responseAverage, '기록 없음');
    });
  });

  group('상세', () {
    test('비상: 지난 시간, 확인한 사람, 지금 집 안', () {
      final detail = presentDetail(
        alert(
          kind: 'emergency',
          stage: 'agency',
          createdAt: kstAt(20, 9, 54),
          lastMotionAt: kstAt(20, 9, 53),
          actions: [
            system('notified_agency', kstAt(20, 9, 54)),
            member('acknowledged', kstAt(20, 9, 57)),
          ],
        ),
        now: now,
        device: DeviceNow(
          lastMotionAt: kstAt(20, 9, 53),
          tempC: 21.4,
          humidity: 38,
          envAt: kstAt(20, 9, 59).add(const Duration(seconds: 41)),
        ),
      );
      expect(detail, isA<EmergencyAlert>());
      final e = detail as EmergencyAlert;
      expect(e.title, '비상 버튼을 눌렀어요');
      expect(e.elapsedLabel, '6분');
      expect(e.elapsedFraction, closeTo(0.2, 0.001));
      expect(e.escalationNote, endsWith('보호자2가 09:57에 확인했어요.'));
      expect(e.env.temperature, '21.4°C');
      expect(e.env.humidity, '38%');
      expect(e.env.receivedAt, '09:59:41 수신');
      expect(e.env.motionAgo, '7분 전');
      expect(e.timeline.map((t) => t.label), [
        '마지막 움직임',
        '비상 버튼 3초',
        '기관에 알림',
        '보호자2 확인',
      ]);
      expect(e.timeline[3].detail, '3분 만에');
      expect(e.state, AlertState.open);
    });

    test('대답 없음: 확인 전에는 마감까지 남은 시간', () {
      final d =
          presentDetail(
                alert(
                  createdAt: kstAt(20, 9, 35),
                  lastMotionAt: kstAt(20, 1, 12),
                ),
                now: now,
                device: DeviceNow(lastMotionAt: kstAt(20, 1, 12)),
                hours: [
                  HourMotion(kstAt(19, 11, 0), 47),
                  HourMotion(kstAt(20, 0, 0), 8),
                ],
              )
              as NoResponseAlert;
      expect(d.description, startsWith('중계동 B · 8시간 23분 동안 움직임이 없어'));
      expect(d.deadlineTitle, '보호자 확인 마감 10:05');
      expect(d.remainingLabel, '5분');
      expect(d.remainingFraction, closeTo(5 / 30, 0.001));
      expect(d.motion.length, 24);
      expect(d.motion.first, 47); // 어제 11시
      expect(d.motion[13], 8); // 0시
      expect(d.quietFrom, 15); // 1시 칸 다음부터
      expect(d.axis, ['11시', '17시', '23시', '5시', '지금']);
      expect(d.quietNote, '01:12 이후 8시간 48분 움직임 없음');
    });

    test('대답 없음: 확인했으면 기관으로 넘어가지 않는다고 보인다', () {
      final d =
          presentDetail(
                alert(
                  state: 'acknowledged',
                  createdAt: kstAt(20, 9, 30),
                  actions: [member('acknowledged', kstAt(20, 9, 41))],
                ),
                now: now,
              )
              as NoResponseAlert;
      expect(d.deadlineTitle, '보호자2가 09:41에 확인했어요');
      expect(d.deadlineNote, '기관 담당자에게 넘어가지 않아요.');
      expect(d.state, AlertState.acknowledged);
    });

    test('대답 없음: 기관으로 넘어간 뒤 확인했거나 담당자가 확인했으면 넘어가지 않는다고 하지 않는다', () {
      final late =
          presentDetail(
                alert(
                  state: 'acknowledged',
                  stage: 'agency',
                  createdAt: kstAt(20, 9, 0),
                  actions: [member('acknowledged', kstAt(20, 9, 41))],
                ),
                now: now,
              )
              as NoResponseAlert;
      expect(late.deadlineNote, '기관 담당자도 이 알림을 보고 있어요.');
      final staff =
          presentDetail(
                alert(
                  state: 'acknowledged',
                  createdAt: kstAt(20, 9, 30),
                  actions: [
                    member(
                      'acknowledged',
                      kstAt(20, 9, 35),
                      name: '담당1',
                      role: 'staff',
                    ),
                  ],
                ),
                now: now,
              )
              as NoResponseAlert;
      expect(staff.deadlineTitle, '담당자 담당1이 09:35에 확인했어요');
      expect(staff.deadlineNote, '기관 담당자도 이 알림을 보고 있어요.');
    });

    test('대답 없음: 알림 뒤에 움직였으면 설명은 알림 때 값, 지금은 움직인 시각을 보인다', () {
      final d =
          presentDetail(
                alert(
                  createdAt: kstAt(20, 9, 30),
                  lastMotionAt: kstAt(20, 1, 30),
                ),
                now: now,
                device: DeviceNow(lastMotionAt: kstAt(20, 9, 50)),
              )
              as NoResponseAlert;
      expect(d.description, contains('8시간 동안 움직임이 없어'));
      expect(d.quietNote, '알림 뒤 09:50에 움직임이 있었어요');
    });

    test('이름 뒤 조사는 받침에 맞춘다', () {
      expect(subj('보호자2'), '보호자2가');
      expect(subj('보호자1'), '보호자1이');
      expect(subj('보람'), '보람이');
      expect(subj('하늘'), '하늘이');
    });

    test('확인한 온도·끊김 알림은 저절로 닫히지 않는다고 안내한다', () {
      final d =
          presentDetail(
                alert(
                  kind: 'temp_low',
                  state: 'acknowledged',
                  createdAt: kstAt(20, 9, 0),
                ),
                now: now,
              )
              as InfoAlert;
      expect(d.guide, contains('저절로 닫히지 않아요'));
    });

    test('기관까지 넘어간 끊김 알림은 다시 연결돼도 저절로 닫히지 않는다고 안내한다', () {
      final d =
          presentDetail(
                alert(
                  kind: 'offline',
                  stage: 'agency',
                  createdAt: kstAt(20, 3, 0),
                ),
                now: now,
              )
              as InfoAlert;
      expect(d.guide, contains('저절로 닫히지 않아요'));
      expect(d.guide, isNot(contains('저절로 닫혀요')));
    });

    test('대답 없음: 30분이 지나 기관 단계면 넘어갔다고 보인다', () {
      final d =
          presentDetail(
                alert(stage: 'agency', createdAt: kstAt(20, 9, 0)),
                now: now,
              )
              as NoResponseAlert;
      expect(d.deadlineTitle, '기관 담당자에게 넘어갔어요');
      expect(d.quietNote, '움직임 기록이 없어요');
    });

    test('연결 끊김·온도는 따로 상세를 보인다', () {
      final offline =
          presentDetail(
                alert(
                  kind: 'offline',
                  createdAt: kstAt(20, 9, 0),
                  occurredAt: kstAt(20, 8, 0),
                ),
                now: now,
              )
              as InfoAlert;
      expect(offline.kind, InfoKind.offline);
      expect(offline.title, '기기 소식이 없어요');
      expect(offline.time, '08:00');
      expect(offline.description, '중계동 B · 08:00 이후 기기에서 소식이 오지 않아요.');
      expect(offline.guide, contains('전원 플러그와 집 와이파이'));
      expect(offline.guide, endsWith('다시 연결되면 알림이 저절로 닫혀요.'));
      expect(offline.env, isNull);
      expect(offline.timeline.last.label, '확인 대기 중');

      final hot =
          presentDetail(
                alert(
                  kind: 'temp_high',
                  testMode: true,
                  createdAt: kstAt(20, 9, 0),
                ),
                now: now,
              )
              as InfoAlert;
      expect(hot.kind, InfoKind.temperature);
      expect(hot.title, '[시험] 실내 온도가 높아요');
    });
  });

  test('대답 없음 그래프: 기록이 없는 시간(covered_min 0)은 0이 아니라 빈칸이다', () {
    final hours = [
      HourMotion.fromJson({
        'hour': kstAt(20, 8, 0).toIso8601String(),
        'motion': 0,
        'covered_min': 0,
      }),
      HourMotion.fromJson({
        'hour': kstAt(20, 9, 0).toIso8601String(),
        'motion': 0,
        'covered_min': 60,
      }),
    ];
    expect(hours.map((h) => h.motion), [null, 0]);
    final d =
        presentDetail(
              alert(createdAt: kstAt(20, 9, 30)),
              now: now,
              hours: hours,
            )
            as NoResponseAlert;
    expect(d.motion[21], isNull); // 8시
    expect(d.motion[22], 0); // 9시
  });

  group('서버가 만들 수 있는 상태마다 문장이 사실과 맞다', () {
    // 종류 × 단계 × 상태 × 처리한 사람 × 상황이 끝났는지
    for (final kind in [
      'emergency',
      'no_response',
      'temp_high',
      'temp_low',
      'offline',
    ]) {
      for (final stage in ['guardian', 'agency']) {
        if (kind == 'emergency' && stage == 'guardian') continue; // 처음부터 기관
        for (final (state, type, role) in [
          ('open', null, null),
          for (final role in ['guardian', 'staff']) ...[
            ('acknowledged', 'acknowledged', role),
            if (stage == 'agency') ('visit_requested', 'visit_requested', role),
            ('closed', 'closed', role),
          ],
          ('closed', null, null), // 시스템이 닫음
        ]) {
          final auto = state == 'closed' && type == null;
          final canEnd = kind == 'offline' || kind.startsWith('temp');
          if (auto && (!canEnd || (kind == 'offline' && stage == 'agency'))) {
            continue;
          }
          for (final ended in [false, true]) {
            if (ended && !canEnd) continue;
            if (auto && !ended) continue;
            // 저절로 닫히는 조건이면 끝난 채로 열려 있지 않다
            final autoCloses =
                state == 'open' && !(kind == 'offline' && stage == 'agency');
            if (ended && autoCloses) continue;
            final name = '$kind/$stage/$state/${role ?? '-'}/끝남=$ended';
            test(name, () {
              final row = alert(
                kind: kind,
                stage: stage,
                state: state,
                createdAt: kstAt(19, 22, 0),
                closedAt: state == 'closed' ? kstAt(19, 23, 0) : null,
                closeReason: state == 'closed' ? 'normal' : null,
                actions: [
                  if (type != null)
                    member(type, kstAt(19, 22, 10), role: role!),
                  if (ended)
                    system(
                      kind == 'offline' ? 'reconnected' : 'temp_normal',
                      kstAt(19, 22, 30),
                    ),
                  if (auto) system('closed', kstAt(19, 22, 30)),
                ],
              );
              final d = presentDetail(row, now: now);
              final log = switch (d) {
                EmergencyAlert() => d.timeline,
                InfoAlert() => d.timeline,
                NoResponseAlert() => const <TimelineEntry>[],
              };
              final text = [
                d.title,
                d.description,
                if (d is EmergencyAlert) d.escalationNote,
                if (d is NoResponseAlert) ...[d.deadlineTitle, d.deadlineNote],
                if (d is InfoAlert) d.guide,
                for (final e in log) e.label,
                for (final o in presentList([row], now).ongoing) o.statusText,
              ].join('\n');

              // 어제 일은 날짜가 붙는다
              expect(d.time, '12.19 22:00');
              for (final e in log) {
                if (e.label != '확인 대기 중') expect(e.time, startsWith('12.19'));
              }
              if (type != null || state == 'closed') {
                expect(text, isNot(contains('아무도 확인하지 않았어요')));
                expect(text, isNot(contains('확인 대기 중')));
                expect(text, isNot(contains('확인 전')));
              }
              if (state == 'closed' || ended) {
                expect(text, isNot(contains('이어지고 있어요')));
                expect(text, isNot(contains('소식이 오지 않아요')));
              }
              if (stage == 'agency' || role == 'staff') {
                expect(text, isNot(contains('넘어가지 않아요')));
              }
              expect(
                text.contains('저절로 닫혀요'),
                canEnd && autoCloses,
                reason: '서버가 저절로 닫는 알림에만 그렇게 안내한다',
              );
              if (type == 'visit_requested') {
                expect(text, contains('방문'));
                expect(text, isNot(contains('에 확인했어요')));
              }
            });
          }
        }
      }
    }

    test('비상: 닫힌 뒤에는 지난 시간이 더 늘지 않는다', () {
      final d =
          presentDetail(
                alert(
                  kind: 'emergency',
                  stage: 'agency',
                  state: 'closed',
                  createdAt: kstAt(19, 22, 0),
                  closedAt: kstAt(19, 22, 12),
                  actions: [member('closed', kstAt(19, 22, 12))],
                ),
                now: now,
              )
              as EmergencyAlert;
      expect(d.elapsedLabel, '12분');
      expect(d.escalationNote, contains('보호자2가 12.19 22:12에 알림을 닫았어요'));
    });

    test('대답 없음: 뒤늦게 버튼을 누르셨으면 알린다', () {
      final d = presentDetail(
        alert(
          createdAt: kstAt(20, 9, 30),
          actions: [system('check_ok_late', kstAt(20, 9, 42))],
        ),
        now: now,
      );
      expect(d.description, endsWith('09:42에 늦게 버튼을 누르셨어요.'));
    });

    test('확인 중에 끊긴 알림은 그렇다고 보인다 (I3 5절)', () {
      final d = presentDetail(
        alert(
          kind: 'offline',
          createdAt: kstAt(20, 9, 0),
          occurredAt: kstAt(20, 8, 0),
          checkStartedAt: kstAt(20, 7, 58),
        ),
        now: now,
      );
      expect(d.description, contains('여쭤보던 중에 끊겼어요'));
    });
  });

  group('담당자가 없는 가구 (I3 3절 "기관 연결")', () {
    test('기관에 알렸다고 하지 않는다', () {
      for (final (kind, stage, created) in [
        ('emergency', 'agency', kstAt(20, 9, 50)),
        ('no_response', 'guardian', kstAt(20, 9, 50)),
        ('no_response', 'agency', kstAt(20, 9, 0)),
        ('offline', 'agency', kstAt(20, 1, 0)),
      ]) {
        final row = alert(
          kind: kind,
          stage: stage,
          createdAt: created,
          actions: [if (stage == 'agency') system('notified_agency', created)],
        );
        final d = presentDetail(row, now: now, staffed: false);
        final text = [
          if (d is EmergencyAlert) ...[
            d.escalationTitle,
            d.escalationNote,
            for (final e in d.timeline) e.label,
          ],
          if (d is NoResponseAlert) ...[d.deadlineTitle, d.deadlineNote],
          if (d is InfoAlert) ...[d.guide, for (final e in d.timeline) e.label],
          presentList([row], now, unstaffed: {'h1'}).ongoing.single.statusText,
        ].join('\n');
        for (final wrong in ['기관에도', '기관에 같이', '넘어갔어요', '넘어가요', '기관에 알림']) {
          expect(text, isNot(contains(wrong)), reason: '$kind/$stage');
        }
      }
    });
  });

  group('늦게 도착하거나 닫힌 알림', () {
    test('비상: 지난 시간은 누른 때부터 세고 늦게 받았다고 알린다', () {
      final d =
          presentDetail(
                alert(
                  kind: 'emergency',
                  stage: 'agency',
                  occurredAt: kstAt(20, 5, 0),
                  createdAt: kstAt(20, 9, 59),
                ),
                now: now,
              )
              as EmergencyAlert;
      expect(d.time, '05:00');
      expect(d.elapsedLabel, '5시간');
      expect(d.description, contains('09:59에 늦게 도착했어요'));
    });

    test('대답 없음: 움직임 없던 시간은 일이 생긴 때까지, 마감은 받은 때부터 센다', () {
      final d =
          presentDetail(
                alert(
                  occurredAt: kstAt(20, 8, 0),
                  createdAt: kstAt(20, 9, 50),
                  lastMotionAt: kstAt(20, 0, 0),
                ),
                now: now,
              )
              as NoResponseAlert;
      expect(d.description, contains('8시간 동안 움직임이 없어'));
      expect(d.deadlineTitle, '보호자 확인 마감 10:20');
    });

    test('기기 시계가 틀리면 받은 시각을 보인다', () {
      final d = presentDetail(
        alert(
          kind: 'emergency',
          stage: 'agency',
          occurredAt: DateTime.utc(1970),
          createdAt: kstAt(20, 9, 59),
        ),
        now: now,
      );
      expect(d.time, '09:59');
      expect(d.description, isNot(contains('늦게 도착')));
    });

    test('닫힌 대답 없음은 지금 움직임이 아니라 알림 때 값을 보인다', () {
      final d =
          presentDetail(
                alert(
                  state: 'closed',
                  createdAt: kstAt(18, 9, 0),
                  closedAt: kstAt(18, 9, 20),
                  closeReason: 'normal',
                  lastMotionAt: kstAt(18, 1, 0),
                  actions: [member('closed', kstAt(18, 9, 20))],
                ),
                now: now,
                device: DeviceNow(lastMotionAt: kstAt(20, 9, 55)),
                hours: [HourMotion(kstAt(18, 1, 0), 5)],
              )
              as NoResponseAlert;
      expect(d.quietNote, '12.18 01:00부터 알림까지 8시간 움직임 없음');
      expect(d.motion[15], 5); // 18일 1시, 마지막 칸이 9시
      expect(d.axis.last, '닫음');
    });

    test('처리 완료에도 시험 알림 표시가 있고, 흉내 온도에는 시험이라고 붙는다', () {
      final row = alert(
        testMode: true,
        state: 'closed',
        createdAt: kstAt(20, 9, 0),
        closedAt: kstAt(20, 9, 5),
      );
      expect(presentClosed(row).summary, startsWith('[시험] '));
      final d =
          presentDetail(
                alert(
                  kind: 'emergency',
                  stage: 'agency',
                  createdAt: kstAt(20, 9, 0),
                ),
                now: now,
                device: DeviceNow(tempC: 35, envAt: now, envSimulated: true),
              )
              as EmergencyAlert;
      expect(d.env.temperature, '35.0°C (시험)');
    });
  });

  test('서버가 주는 모양 그대로 읽는다 (처리 기록·기기 상태·시간별 움직임·담당자 수)', () async {
    final row = {
      'id': 'a1',
      'alert_no': 7,
      'household_id': 'h1',
      'household': {'alias': '중계동 B'},
      'kind': 'no_response',
      'stage': 'guardian',
      'state': 'acknowledged',
      'test_mode': false,
      'occurred_at': '2026-12-20T00:30:00+00:00',
      'created_at': '2026-12-20T00:30:01+00:00',
      'closed_at': null,
      'close_reason': null,
      'last_motion_at': '2026-12-19T16:30:00+00:00',
      'check_started_at': '2026-12-20T00:15:00+00:00',
      'alert_actions': [
        {
          'actor': 'member',
          'type': 'acknowledged',
          'created_at': '2026-12-20T00:41:00+00:00',
          'member_id': 'm1',
          'member': {'display_name': '보호자2', 'role': 'guardian'},
        },
        {
          'actor': 'system',
          'type': 'notified_guardian',
          'created_at': '2026-12-20T00:30:02+00:00',
          'member_id': null,
          'member': null,
        },
      ],
    };
    final requests = <http.Request>[];
    final repo = SupabaseAlertRepository(
      SupabaseClient(
        'https://example.supabase.co',
        'sb_publishable_test',
        httpClient: MockClient((req) async {
          requests.add(req);
          final one = (req.headers['Accept'] ?? '').contains('object');
          final Object body = switch (req.url.path.split('/').last) {
            'alerts' => one ? row : [row],
            'device_status' => [
              {
                'last_seen_at': '2026-12-20T00:59:00+00:00',
                'last_motion_at': '2026-12-19T16:30:00+00:00',
                'temp_c': 21.4,
                'humidity': 38,
                'env_at': '2026-12-20T00:59:00+00:00',
                'env_simulated': false,
                'ask_times': ['2026-12-20T00:15:00+00:00'],
              },
            ],
            'hourly_activity' => [
              {
                'hour': '2026-12-19T16:00:00+00:00',
                'motion': 5,
                'covered_min': 60,
              },
            ],
            _ => [
              {'household_id': 'h1', 'staff_count': 0},
            ],
          };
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
    final d = await repo.fetchDetail('a1') as NoResponseAlert;
    expect(d.deadlineTitle, '보호자2가 09:41에 확인했어요');
    expect(d.staffed, isFalse);
    expect(d.quietNote, '01:30 이후 8시간 30분 움직임 없음');
    expect(d.motion.whereType<double>(), [5]);
    final hourly = requests
        .firstWhere((r) => r.url.path.endsWith('/hourly_activity'))
        .url;
    expect(hourly.queryParametersAll['hour'], [
      'gte.2026-12-19T01:00:00.000Z',
      'lte.2026-12-20T01:00:00.000Z',
    ]);

    final closed = await repo.fetchClosed('a1');
    expect(closed.stats.first.value, '10분');
  });

  group('처리 기록과 처리 완료(B8)', () {
    test('지운 사용자·다른 가구로 간 사람·이름 없는 담당자를 가른다', () {
      expect(
        actorName(ActionRow(actor: 'member', type: 'closed', createdAt: now)),
        '삭제된 사용자',
      );
      expect(
        actorName(
          ActionRow(
            actor: 'member',
            type: 'closed',
            createdAt: now,
            memberId: 'm-9',
          ),
        ),
        '이전 구성원',
      );
      expect(
        actorName(member('closed', now, name: null, role: 'staff')),
        '담당자',
      );
      expect(
        actorName(member('acknowledged', now, name: '하늘', role: 'staff')),
        '담당자 하늘',
      );
    });

    test('처리 완료: 확인·닫음까지 걸린 시간과 닫은 사람', () {
      final closed = presentClosed(
        alert(
          state: 'closed',
          createdAt: kstAt(20, 9, 30),
          closedAt: kstAt(20, 9, 44),
          closeReason: 'normal',
          actions: [
            system('notified_guardian', kstAt(20, 9, 30)),
            member('acknowledged', kstAt(20, 9, 41)),
            member('closed', kstAt(20, 9, 44)),
          ],
        ),
      );
      expect(closed.summary, '중계동 B · 대답 없음 · 정상');
      expect(closed.date, '12월 20일');
      expect(closed.stats.map((s) => s.value), ['11분', '14분', '보호자2']);
      expect(closed.log.last.label, '보호자2 알림 닫음 · 정상');
      expect(closed.log.map((e) => e.label), isNot(contains('확인 대기 중')));
    });

    test('시스템이 닫은 알림은 "자동으로 닫힘"', () {
      final entries = timeline(
        alert(
          kind: 'offline',
          state: 'closed',
          createdAt: kstAt(20, 9, 0),
          closedAt: kstAt(20, 9, 30),
          closeReason: 'device_issue',
          actions: [
            system('reconnected', kstAt(20, 9, 30)),
            system('closed', kstAt(20, 9, 30)),
          ],
        ),
        now,
      );
      expect(entries.map((e) => e.label), [
        '마지막으로 기기 소식 받음',
        '기기 다시 연결됨',
        '자동으로 닫힘 · 기기 문제',
      ]);
    });
  });

  group('서버 요청', () {
    late List<http.Request> requests;
    late SupabaseAlertRepository repo;

    setUp(() {
      requests = [];
      final client = SupabaseClient(
        'https://example.supabase.co',
        'sb_publishable_test',
        httpClient: MockClient((req) async {
          requests.add(req);
          final path = req.url.path;
          if (path.endsWith('/rpc/ack_alert') ||
              path.endsWith('/rpc/request_visit') ||
              path.endsWith('/rpc/close_alert')) {
            return http.Response('{}', 200, request: req);
          }
          if (path.endsWith('/alerts')) {
            // .single()은 행 하나를 객체로 달라고 한다
            final one = (req.headers['Accept'] ?? '').contains('object');
            final rows = [
              {
                'id': 'a1',
                'alert_no': 7,
                'household_id': 'h1',
                'household': {'alias': '중계동 B'},
                'kind': 'offline',
                'stage': 'guardian',
                'state': 'open',
                'test_mode': false,
                'occurred_at': '2026-12-19T23:00:00+00:00',
                'created_at': '2026-12-20T00:00:00+00:00',
                'closed_at': null,
                'close_reason': null,
                'last_motion_at': null,
                'check_started_at': null,
                'alert_actions': [],
              },
            ];
            return http.Response(
              jsonEncode(one ? rows.single : rows),
              200,
              headers: {'content-type': 'application/json'},
              request: req,
            );
          }
          return http.Response(
            '[]',
            200,
            headers: {'content-type': 'application/json'},
            request: req,
          );
        }),
      );
      repo = SupabaseAlertRepository(client, clock: () => now);
    });

    test('목록은 열린 알림과 최근 알림을 가구 별칭·처리 기록과 함께 읽는다', () async {
      final list = await repo.fetchAlerts();
      expect(list.ongoing.single.alias, '중계동 B');
      expect(requests.last.url.path, endsWith('/household_status'));
      final q = requests.first.url.queryParameters;
      expect(q['select'], contains('household:households(alias)'));
      expect(q['select'], contains('alert_actions(actor'));
      expect(q['or'], startsWith('(state.neq.closed,closed_at.gte.'));
    });

    test('상세는 그 가구의 기기 상태도 읽는다', () async {
      final detail = await repo.fetchDetail('a1');
      expect(detail, isA<InfoAlert>());
      expect(requests.map((r) => r.url.path.split('/').last), [
        'alerts',
        'device_status',
        'household_status',
      ]);
      expect(requests[1].url.queryParameters['household_id'], 'eq.h1');
    });

    test('확인·방문 요청·닫기는 I3 함수를 부른다', () async {
      await repo.acknowledge('a1');
      await repo.requestVisit('a1');
      await repo.close('a1', CloseReason.outing);
      expect(requests.map((r) => r.url.path.split('/').last), [
        'ack_alert',
        'request_visit',
        'close_alert',
      ]);
      expect(jsonDecode(requests[0].body), {'p_alert_id': 'a1'});
      expect(jsonDecode(requests[2].body), {
        'p_alert_id': 'a1',
        'p_reason': 'outing',
      });
    });
  });

  group('작은 폰과 큰 글자에서도 넘치지 않는다', () {
    AlertRow row(String kind, {String state = 'acknowledged'}) => alert(
      kind: kind,
      stage: 'agency',
      state: state,
      testMode: true,
      createdAt: kstAt(18, 21, 59),
      occurredAt: kstAt(18, 20, 0),
      closedAt: state == 'closed' ? kstAt(19, 22, 30) : null,
      closeReason: state == 'closed' ? 'device_issue' : null,
      lastMotionAt: kstAt(18, 11, 0),
      checkStartedAt: kstAt(18, 19, 45),
      actions: [
        system('notified_guardian', kstAt(18, 22, 0)),
        system('notified_agency', kstAt(18, 22, 30)),
        member('acknowledged', kstAt(18, 22, 40), role: 'staff'),
        system('check_ok_late', kstAt(18, 22, 45)),
        if (state == 'closed') member('closed', kstAt(19, 22, 30)),
      ],
    );
    final device = DeviceNow(
      lastMotionAt: kstAt(19, 11, 0),
      tempC: 13.8,
      humidity: 55,
      envAt: kstAt(19, 11, 0),
      envSimulated: true,
    );
    const kinds = ['emergency', 'no_response', 'temp_low', 'offline'];

    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        final where = '${size.width.toInt()}×${size.height.toInt()} 글자 $scale배';
        Future<void> check(
          WidgetTester tester,
          String path,
          _FakeRepo repo,
        ) async {
          await pumpApp(
            tester,
            ProviderContainer(
              overrides: [alertRepositoryProvider.overrideWithValue(repo)],
            ),
            signedIn: true,
            location: path,
            textScale: scale,
          );
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        for (final kind in kinds) {
          testWidgets('상세 $kind $where', (tester) async {
            await check(
              tester,
              Routes.alertDetail('a1'),
              _FakeRepo(
                presentDetail(
                  row(kind),
                  now: now,
                  device: device,
                  staffed: false,
                ),
              ),
            );
          });
        }
        testWidgets('목록 $where', (tester) async {
          await check(
            tester,
            Routes.alerts,
            _FakeRepo(presentDetail(row('offline'), now: now))
              ..list = presentList([
                for (final k in kinds) ...[row(k), row(k, state: 'closed')],
              ], now),
          );
        });
        testWidgets('처리 완료 $where', (tester) async {
          await check(
            tester,
            Routes.alertClosed('a1'),
            _FakeRepo(presentDetail(row('offline'), now: now))
              ..closed = presentClosed(row('no_response', state: 'closed')),
          );
        });
      }
    }
  });

  test('서버가 답한 처리 오류는 보호자가 읽을 글로 바꾼다', () async {
    SupabaseAlertRepository failing(int status, Map<String, Object?> body) =>
        SupabaseAlertRepository(
          SupabaseClient(
            'https://example.supabase.co',
            'sb_publishable_test',
            httpClient: MockClient(
              (req) async => http.Response(
                jsonEncode(body),
                status,
                headers: {'content-type': 'application/json'},
                request: req,
              ),
            ),
          ),
        );
    Future<String> messageOf(Future<void> call) async {
      try {
        await call;
      } on AlertActionException catch (e) {
        return e.message;
      }
      return '';
    }

    // 앱이 부르는 함수가 서버에 없을 때
    expect(
      await messageOf(
        failing(404, {
          'code': 'PGRST202',
          'message': 'Could not find the function',
        }).requestVisit('a1'),
      ),
      '아직 준비 중인 기능이에요.',
    );
    expect(
      await messageOf(
        failing(400, {
          'code': 'P0001',
          'message': 'alert_not_found',
        }).acknowledge('a1'),
      ),
      '이 알림을 처리할 수 없어요. 가구 연결을 확인해 주세요.',
    );
    expect(
      await messageOf(
        failing(400, {
          'code': 'P0001',
          'message': 'alert_already_closed',
        }).requestVisit('a1'),
      ),
      '이미 닫힌 알림이에요.',
    );
  });

  group('화면', () {
    testWidgets('연결 끊김 알림 상세를 보인다', (tester) async {
      final repo = _FakeRepo(
        presentDetail(
          alert(kind: 'offline', createdAt: kstAt(20, 9, 0)),
          now: now,
        ),
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      expect(find.text('기기 소식이 없어요'), findsOneWidget);
      expect(find.textContaining('전원 플러그와 집 와이파이'), findsOneWidget);
      expect(find.text('처리 기록'), findsOneWidget);
    });

    testWidgets('확인 요청이 실패하면 다시 해 달라고 알린다', (tester) async {
      final repo = _FakeRepo(
        presentDetail(
          alert(kind: 'temp_low', createdAt: kstAt(20, 9, 0)),
          now: now,
        ),
        failActions: true,
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      await tap(tester, find.text('확인했어요'));
      expect(find.textContaining('처리하지 못했어요'), findsOneWidget);
      expect(find.text('확인했어요'), findsOneWidget); // 그대로 확인 전
    });

    testWidgets('이미 닫힌 알림을 열면 처리 버튼 대신 닫혔다고 보인다', (tester) async {
      final repo = _FakeRepo(
        presentDetail(
          alert(
            kind: 'temp_low',
            state: 'closed',
            createdAt: kstAt(20, 9, 0),
            closedAt: kstAt(20, 9, 20),
            closeReason: 'normal',
          ),
          now: now,
        ),
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      expect(find.text('닫힌 알림'), findsOneWidget);
      expect(find.text('이미 닫힌 알림이에요'), findsOneWidget);
      expect(find.text('기관 담당자에게 방문 요청'), findsNothing);
    });

    testWidgets('그사이 닫힌 알림에 방문을 요청하면 알리고 닫힌 상세로 바꾼다', (tester) async {
      AlertDetail detail(String state) => presentDetail(
        alert(
          state: state,
          createdAt: kstAt(20, 9, 50),
          closedAt: state == 'closed' ? kstAt(20, 9, 55) : null,
          closeReason: state == 'closed' ? 'normal' : null,
        ),
        now: now,
      );
      final repo = _FakeRepo(
        detail('open'),
        failActions: true,
        failure: const AlertActionException('이미 닫힌 알림이에요.'),
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      repo.detail = detail('closed'); // 다른 사람이 닫음
      await tap(tester, find.text('기관 담당자에게 방문 요청'));
      expect(find.text('이미 닫힌 알림이에요.'), findsOneWidget);
      expect(find.text('닫힌 알림'), findsOneWidget);
      expect(find.text('기관 담당자에게 방문 요청'), findsNothing);
    });

    testWidgets('대답 없음 상세의 고리는 확인한 뒤 "확인 완료"로 보인다', (tester) async {
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [
            alertRepositoryProvider.overrideWithValue(
              _FakeRepo(
                presentDetail(
                  alert(
                    state: 'acknowledged',
                    createdAt: kstAt(20, 9, 35),
                    actions: [member('acknowledged', kstAt(20, 9, 41))],
                  ),
                  now: now,
                ),
              ),
            ),
          ],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      expect(find.text('완료'), findsOneWidget);
      expect(find.text('남음'), findsNothing);
      expect(find.textContaining('예시'), findsNothing);
    });

    testWidgets('담당자가 없는 가구에서는 방문 요청을 누를 수 없다', (tester) async {
      final repo = _FakeRepo(
        presentDetail(
          alert(createdAt: kstAt(20, 9, 50)),
          now: now,
          staffed: false,
        ),
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      expect(find.text('기관 담당자에게 방문 요청'), findsNothing);
      expect(find.textContaining('방문을 요청할 수 없어요'), findsOneWidget);
    });

    testWidgets('서버가 답한 오류는 그 글을 보인다', (tester) async {
      final repo = _FakeRepo(
        presentDetail(
          alert(kind: 'temp_low', createdAt: kstAt(20, 9, 0)),
          now: now,
        ),
        failActions: true,
        failure: const AlertActionException('아직 준비 중인 기능이에요.'),
      );
      await pumpApp(
        tester,
        ProviderContainer(
          overrides: [alertRepositoryProvider.overrideWithValue(repo)],
        ),
        signedIn: true,
        location: Routes.alertDetail('a1'),
      );
      await tap(tester, find.text('확인했어요'));
      expect(find.text('아직 준비 중인 기능이에요.'), findsOneWidget);
    });
  });
}

class _FakeRepo implements AlertRepository {
  _FakeRepo(this.detail, {this.failActions = false, Object? failure})
    : failure = failure ?? Exception('offline');

  AlertDetail detail;
  final bool failActions;
  final Object failure;
  AlertList? list;
  ClosedAlert? closed;

  @override
  Future<AlertDetail> fetchDetail(String alertId) async => detail;

  @override
  Future<void> acknowledge(String alertId) async {
    if (failActions) throw failure;
  }

  @override
  Future<void> requestVisit(String alertId) async {
    if (failActions) throw failure;
  }

  @override
  Future<void> close(String alertId, CloseReason reason) async {
    if (failActions) throw failure;
  }

  @override
  Future<AlertList> fetchAlerts() async => list ?? presentList([], now);

  @override
  Future<ClosedAlert> fetchClosed(String alertId) async =>
      closed ?? (throw UnimplementedError());

  @override
  Future<List<PushPreview>> fetchPushPreviews() async => [];
}
