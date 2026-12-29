// 음성 바로 보내기(F12): 전달 단계, 밤 규칙, 크기 맞추기, 서버 요청, 녹음·밤·전달 상태 화면
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anbu_guardian/core/platform/system_settings.dart';
import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_models.dart';
import 'package:anbu_guardian/features/device_registration/presentation/registration_providers.dart';
import 'package:anbu_guardian/features/life_settings/domain/life_settings.dart';
import 'package:anbu_guardian/features/life_settings/presentation/life_settings_providers.dart';
import 'package:anbu_guardian/features/voice/domain/voice_audio.dart';
import 'package:anbu_guardian/features/voice/domain/voice_recording.dart';
import 'package:anbu_guardian/features/voice/presentation/voice_providers.dart';
import 'package:anbu_guardian/features/voice_push/data/mock_voice_push_repository.dart';
import 'package:anbu_guardian/features/voice_push/data/supabase_voice_push_repository.dart';
import 'package:anbu_guardian/features/voice_push/data/voice_push_presenter.dart';
import 'package:anbu_guardian/features/voice_push/domain/voice_push_models.dart';
import 'package:anbu_guardian/features/voice_push/domain/voice_push_repository.dart';
import 'package:anbu_guardian/features/voice_push/presentation/voice_push_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

/// 한국 시간 [day]일 [hour]:[minute] (2026년 12월)
DateTime _kst(int day, int hour, [int minute = 0, int second = 0]) =>
    DateTime.utc(
      2026,
      12,
      day,
      hour,
      minute,
      second,
    ).subtract(const Duration(hours: 9));

/// 크기가 [level]인 소리 [seconds]초
Uint8List _pcm(double seconds, {int rate = 16000, int level = 8000}) {
  final n = (rate * seconds).round();
  final d = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    d.setInt16(i * 2, i.isEven ? level : -level, Endian.little);
  }
  return d.buffer.asUint8List();
}

/// 16 kHz WAV, 샘플은 [samples]
Uint8List _wav(List<int> samples) {
  final d = ByteData(samples.length * 2);
  for (final (i, s) in samples.indexed) {
    d.setInt16(i * 2, s, Endian.little);
  }
  return (VoiceRecording(16000)..add(d.buffer.asUint8List())).toWav();
}

List<int> _samples(Uint8List wav) {
  final d = ByteData.sublistView(wav, 44);
  return [
    for (var i = 0; i + 1 < d.lengthInBytes; i += 2)
      d.getInt16(i, Endian.little),
  ];
}

VoicePush _push({
  DateTime? createdAt,
  DateTime? playAfter,
  DateTime? deliveredAt,
  DateTime? playedAt,
  DateTime? heardAt,
  DateTime? failedAt,
  int attempts = 0,
  String? by = '보호자5',
}) {
  final created = createdAt ?? _kst(24, 10, 5, 2);
  return VoicePush(
    id: 'p1',
    createdAt: created,
    playAfter: playAfter ?? created,
    duration: const Duration(seconds: 12),
    deliveredAt: deliveredAt,
    playedAt: playedAt,
    heardAt: heardAt,
    failedAt: failedAt,
    attempts: attempts,
    by: by,
  );
}

class _Mic implements VoiceRecorder {
  bool allowed = true;
  int stops = 0;
  late StreamController<Uint8List> input;

  /// 값이 있으면 마이크가 켜지는 데 이만큼 걸린다
  Completer<void>? opening;

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<VoiceInput> start() async {
    await opening?.future;
    input = StreamController();
    return VoiceInput(sampleRate: 16000, pcm: input.stream);
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose() async {}
}

class _Speaker implements VoicePlayer {
  final played = <Uint8List>[];
  Completer<void>? _done;

  @override
  Future<void> play(Uint8List wav) {
    played.add(wav);
    return (_done = Completer<void>()).future;
  }

  @override
  Future<void> stop() async {
    if (_done case final c? when !c.isCompleted) c.complete();
  }

  @override
  Future<void> dispose() => stop();
}

const _home = RegisteredHousehold(householdId: 'h1', alias: '하계동 E');

void main() {
  group('전달 단계', () {
    final created = _kst(24, 10, 5, 2);
    final now = created.add(const Duration(seconds: 5));

    test('약속의 순서대로 정한다: 실패 > 들으셨어요 > 재생 > 받음 > 만료 > 보내는 중', () {
      final t = created.add(const Duration(seconds: 1));
      expect(
        _push(
          deliveredAt: t,
          playedAt: t,
          heardAt: t,
          failedAt: t,
        ).statusAt(now),
        VoicePushStatus.failed,
      );
      expect(
        _push(deliveredAt: t, playedAt: t, heardAt: t).statusAt(now),
        VoicePushStatus.heard,
      );
      expect(
        _push(deliveredAt: t, playedAt: t).statusAt(now),
        VoicePushStatus.played,
      );
      expect(_push(deliveredAt: t).statusAt(now), VoicePushStatus.delivered);
      expect(_push().statusAt(now), VoicePushStatus.sending);
    });

    test('아침 시각이 앞날이면 아침 대기, 24시간이 지나면 만료다', () {
      expect(
        _push(playAfter: _kst(25, 7)).statusAt(now),
        VoicePushStatus.scheduled,
      );
      expect(
        _push().statusAt(created.add(const Duration(hours: 24))),
        VoicePushStatus.sending,
      );
      expect(
        _push().statusAt(created.add(const Duration(hours: 24, seconds: 1))),
        VoicePushStatus.expired,
      );
    });

    test('바로 보낸 음성은 폰 시계가 서버보다 늦어도 아침 대기로 보지 않는다', () {
      final slow = created.subtract(const Duration(seconds: 3));
      expect(_push().statusAt(slow), VoicePushStatus.sending);
      expect(_push().settledAt(slow), isFalse);
    });

    test('받고도 재생 소식이 없고 서버가 다시 주지 않으면 확인하지 못한 것이다', () {
      final late = created.add(const Duration(seconds: 132));
      expect(
        _push(deliveredAt: created, attempts: 2).statusAt(late),
        VoicePushStatus.delivered,
      );
      final third = _push(deliveredAt: created, attempts: 3);
      expect(
        third.statusAt(late.subtract(const Duration(seconds: 1))),
        VoicePushStatus.delivered,
      );
      expect(third.statusAt(late), VoicePushStatus.unconfirmed);
      expect(third.settledAt(late), isTrue);
      expect(
        _push(
          deliveredAt: created,
          attempts: 1,
        ).statusAt(created.add(const Duration(days: 2))),
        VoicePushStatus.unconfirmed,
      );
    });

    test('재생 뒤 30초는 버튼을 기다리고, 10초를 더 지켜본 뒤 멈춘다', () {
      final played = _push(deliveredAt: created, playedAt: now);
      expect(played.waitingForButtonAt(now), isTrue);
      expect(
        played.waitingForButtonAt(now.add(const Duration(seconds: 30))),
        isFalse,
      );
      expect(played.settledAt(now.add(const Duration(seconds: 39))), isFalse);
      expect(played.settledAt(now.add(const Duration(seconds: 40))), isTrue);
      expect(_push().settledAt(now), isFalse);
      expect(_push(deliveredAt: now).settledAt(now), isFalse);
      expect(_push(playAfter: _kst(25, 7)).settledAt(now), isTrue);
      expect(_push(heardAt: now).settledAt(now), isTrue);
      expect(_push(failedAt: now).settledAt(now), isTrue);
      expect(_push().settledAt(created.add(const Duration(hours: 25))), isTrue);
    });
  });

  group('밤 규칙 (한국 시간)', () {
    test('22시부터 7시 전까지가 밤이다', () {
      expect(isQuietHours(_kst(24, 21, 59)), isFalse);
      expect(isQuietHours(_kst(24, 22)), isTrue);
      expect(isQuietHours(_kst(25, 0)), isTrue);
      expect(isQuietHours(_kst(25, 6, 59)), isTrue);
      expect(isQuietHours(_kst(25, 7)), isFalse);
      // 폰의 시간대와 상관없이 한국 시간으로 본다
      expect(isQuietHours(DateTime.utc(2026, 12, 24, 13)), isTrue);
      expect(isQuietHours(DateTime.utc(2026, 12, 24, 12, 59)), isFalse);
    });

    test('다음 아침 7시: 자정 전이면 다음 날, 자정 뒤면 그날', () {
      expect(nextMorning(_kst(24, 22)), _kst(25, 7));
      expect(nextMorning(_kst(24, 22)), DateTime.utc(2026, 12, 24, 22));
      expect(nextMorning(_kst(24, 23, 59)), _kst(25, 7));
      expect(nextMorning(_kst(25, 0)), _kst(25, 7));
      expect(nextMorning(_kst(25, 6, 59)), _kst(25, 7));
      expect(nextMorning(_kst(31, 23)), DateTime.utc(2026, 12, 31, 22));
      expect(nextMorning(_kst(24, 22)).isUtc, isTrue);
      expect(morningDay(nextMorning(_kst(24, 22)), _kst(24, 22)), '내일');
      expect(morningDay(nextMorning(_kst(25, 1)), _kst(25, 1)), '오늘');
    });
  });

  group('녹음한 소리', () {
    test('가장 큰 소리를 0.9 FS로 키운다', () {
      final out = normalizeWav(_wav([0, 1000, -500, 250]), voicePushPeak);
      expect(wavPeak(out), voicePushPeak);
      expect(_samples(out), [0, 29491, -14746, 7373]);
    });

    test('너무 큰 소리는 줄이고, 머리와 원본은 그대로 둔다', () {
      final wav = _wav([-32768, 16384, 32767]);
      final out = normalizeWav(wav, voicePushPeak);
      expect(_samples(out), [-29491, 14746, 29490]);
      expect(out.sublist(0, 44), wav.sublist(0, 44));
      expect(_samples(wav), [-32768, 16384, 32767]);
    });

    test('소리가 없으면 그대로 돌려준다', () {
      final wav = _wav([0, 0, 0]);
      expect(normalizeWav(wav, voicePushPeak), same(wav));
    });

    test('30초까지 담아 서버 한도(duration_ms 30000)를 지킨다', () {
      for (final rate in [16000, 44100]) {
        final r = VoiceRecording(rate, limit: voicePushLimit)
          ..add(_pcm(29, rate: rate))
          ..add(_pcm(5, rate: rate));
        expect(r.isFull, isTrue);
        expect(r.duration, voicePushLimit);
        expect(r.toWav().length, 44 + 30 * 16000 * 2);
      }
      // 가족 음성은 그대로 20초
      expect(VoiceRecording(16000).limit, voiceLimit);
    });
  });

  group('전달 상태 글', () {
    final created = _kst(24, 10, 5, 2);

    test('틀고 버튼을 기다리는 동안 (Figma B11)', () {
      final v = presentVoicePush(
        _push(
          deliveredAt: _kst(24, 10, 5, 3),
          playedAt: _kst(24, 10, 5, 16),
          attempts: 1,
        ),
        alias: '하계동 E',
        now: _kst(24, 10, 5, 20),
      );
      expect(v.status, VoicePushStatus.played);
      expect((v.title, v.subtitle), ('음성을 틀어 드렸어요', '하계동 E 기기에서 재생했어요'));
      expect(v.stats, [('길이', '0:12'), ('보낸 시각', '10:05'), ('보낸 사람', '보호자5')]);
      expect(v.date, '오늘');
      expect(
        [for (final e in v.log) (e.time, e.label)],
        [
          ('10:05:02', '보냄'),
          ('10:05:03', '기기가 받음'),
          ('10:05:16', '재생 끝'),
          ('지금', '어르신 버튼 기다리는 중'),
        ],
      );
      expect(v.log[2].tone, TimelineTone.acknowledged);
      expect(v.log[3].tone, TimelineTone.closed);
    });

    test('들으셨거나 버튼 시간이 지나면 그렇게 쓴다', () {
      final heard = presentVoicePush(
        _push(
          deliveredAt: created,
          playedAt: _kst(24, 10, 5, 16),
          heardAt: _kst(24, 10, 5, 20),
          by: null,
        ),
        alias: '하계동 E',
        now: _kst(24, 10, 6),
      );
      expect(heard.title, '어르신이 들으셨어요');
      expect(heard.log.last.label, '들으셨어요');
      expect(heard.stats.last, ('보낸 사람', '보호자'));

      final missed = presentVoicePush(
        _push(deliveredAt: created, playedAt: _kst(24, 10, 5, 16)),
        alias: '하계동 E',
        now: _kst(24, 10, 7),
      );
      expect(
        (missed.log.last.time, missed.log.last.label),
        ('10:05:46', '버튼은 누르지 않으셨어요'),
      );
    });

    test('받고 한참 지나도 재생 소식이 없으면 기다린다고 쓴다', () {
      final p = _push(deliveredAt: created, attempts: 1);
      String last(Duration after) => presentVoicePush(
        p,
        alias: '하계동 E',
        now: created.add(after),
      ).log.last.label;
      expect(last(const Duration(seconds: 41)), '재생하는 중');
      expect(last(const Duration(seconds: 42)), '재생 소식을 기다리는 중');
    });

    test('밤에 보내 아침을 기다리면 언제 트는지 쓴다', () {
      final v = presentVoicePush(
        _push(createdAt: _kst(24, 23), playAfter: _kst(25, 7)),
        alias: '하계동 E',
        now: _kst(24, 23, 1),
      );
      expect(v.title, '아침 7시에 틀어 드려요');
      expect(v.subtitle, '하계동 E 기기에서 내일 아침 7시에 재생돼요');
      expect(v.log.last.label, '아침 7시를 기다리는 중');
    });

    test('0시대에 일어나시는 집은 하루 뒤로 들리지 않게 쓴다', () {
      final wake = _kst(25, 0, 30);
      expect(morningDay(wake, _kst(24, 22)), '오늘');
      expect(morningDay(wake, _kst(25, 0, 10)), '조금 뒤');
      expect(morningDay(_kst(25, 1), _kst(24, 22)), '내일');
      expect(morningDay(_kst(25, 7), _kst(25, 2)), '오늘');
      final v = presentVoicePush(
        _push(createdAt: _kst(24, 22), playAfter: wake),
        alias: '하계동 E',
        now: _kst(24, 22, 1),
      );
      expect(v.subtitle, '하계동 E 기기에서 오늘 밤 12시 30분에 재생돼요');
    });

    test('보낸 날과 다른 날의 기록에는 날짜를 쓴다', () {
      final v = presentVoicePush(
        _push(
          createdAt: _kst(24, 23),
          playAfter: _kst(25, 7),
          deliveredAt: _kst(25, 7, 0, 1),
          playedAt: _kst(25, 7, 0, 15),
          attempts: 1,
        ),
        alias: '하계동 E',
        now: _kst(25, 8),
      );
      expect(v.date, '12.24');
      expect(
        [for (final e in v.log) e.time],
        ['23:00:00', '12.25 07:00:01', '12.25 07:00:15', '12.25 07:00:45'],
      );
    });

    test('못 틀었거나 실패하면 그렇게 쓴다', () {
      final expired = presentVoicePush(
        _push(),
        alias: '하계동 E',
        now: created.add(const Duration(hours: 25)),
      );
      expect(expired.title, '못 틀었어요');
      expect(expired.date, '12.24');
      expect(expired.stats[1], ('보낸 시각', '12.24 10:05'));
      expect(expired.log.last.tone, TimelineTone.emergency);
      expect(expired.log.last.time, '12.25 10:05:02');

      final failed = presentVoicePush(
        _push(deliveredAt: created, failedAt: created, attempts: 3),
        alias: '하계동 E',
        now: created.add(const Duration(minutes: 1)),
      );
      expect(failed.title, '재생하지 못했어요');
      expect(failed.log.last.label, '재생하지 못함');
      expect(failed.log.last.detail, '3번 시도했어요');
    });
  });

  group('서버', () {
    late List<http.Request> sent;
    late http.Response Function(http.Request) respond;
    http.Response json(http.Request r, Object? body, [int status = 200]) =>
        http.Response(
          jsonEncode(body),
          status,
          request: r,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
    SupabaseVoicePushRepository repo() {
      sent = [];
      return SupabaseVoicePushRepository(
        SupabaseClient(
          'https://example.supabase.co',
          'sb_publishable_test',
          httpClient: MockClient.streaming((r, body) async {
            final copy = http.Request(r.method, r.url)
              ..headers.addAll(r.headers)
              ..bodyBytes = await body.toBytes();
            sent.add(copy);
            final res = respond(copy);
            return http.StreamedResponse(
              Stream.value(res.bodyBytes),
              res.statusCode,
              headers: res.headers,
              request: r,
            );
          }),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
    }

    Future<VoicePushSent> send(SupabaseVoicePushRepository r, {DateTime? at}) =>
        r.send(
          householdId: 'h1',
          path: 'h1/a.wav',
          wav: Uint8List(50),
          duration: const Duration(milliseconds: 12000),
          playAfter: at,
        );

    bool storage(http.Request r) => r.url.path.contains('/storage/');

    test('voice-push 버킷에 올린 뒤 send_voice_push로 보내고 id를 받는다', () async {
      respond = (r) => storage(r)
          ? json(r, {'Key': 'voice-push/h1/a.wav', 'Id': '1'})
          : json(r, 'new-id');
      final r = repo();
      expect(await send(r), (id: 'new-id', already: false));
      expect(sent.first.url.path, endsWith('/object/voice-push/h1/a.wav'));
      expect(sent.first.method, 'POST');
      expect(latin1.decode(sent.first.bodyBytes), contains('audio/wav'));
      expect(sent.last.url.path, '/rest/v1/rpc/send_voice_push');
      expect(jsonDecode(sent.last.body), {
        'p_household_id': 'h1',
        'p_storage_path': 'h1/a.wav',
        'p_duration_ms': 12000,
        'p_play_after': null,
      });

      await send(r, at: _kst(25, 7));
      expect(
        jsonDecode(sent.last.body)['p_play_after'],
        '2026-12-24T22:00:00.000Z',
      );
    });

    test('다시 눌렀을 때 이미 보냈으면 그 음성을 쓰고 두 번 보내지 않는다', () async {
      final duplicate = {
        'statusCode': '409',
        'error': 'Duplicate',
        'message': 'The resource already exists',
      };
      respond = (r) => storage(r)
          ? json(r, duplicate, 400)
          : json(r, [
              {'id': 'old-id'},
            ]);
      expect(await send(repo()), (id: 'old-id', already: true));
      expect(sent.where((r) => r.url.path.contains('/rpc/')), isEmpty);
      expect(sent.last.url.queryParameters['storage_path'], 'eq.h1/a.wav');

      // 올리기만 됐으면 이어서 보낸다
      respond = (r) => storage(r)
          ? json(r, duplicate, 400)
          : r.url.path.contains('/rpc/')
          ? json(r, 'new-id')
          : json(r, []);
      expect(await send(repo()), (id: 'new-id', already: false));
    });

    test('올리지 못하면 보내지 않고 까닭을 알린다', () async {
      Future<void> expectMessage(String status, String text) async {
        respond = (r) =>
            json(r, {'statusCode': status, 'error': 'e', 'message': 'm'}, 400);
        await expectLater(
          send(repo()),
          throwsA(
            isA<VoicePushException>().having(
              (e) => e.message,
              'message',
              contains(text),
            ),
          ),
        );
        expect(sent.where((r) => r.url.path.contains('/rpc/')), isEmpty);
      }

      await expectMessage('403', '보호자만');
      await expectMessage('404', '준비 중');
      await expectMessage('500', '올리지 못했어요');
    });

    test('함수의 오류 키를 보호자가 읽을 글로 바꾼다', () async {
      Future<void> expectMessage(Map<String, String> error, String text) async {
        respond = (r) =>
            storage(r) ? json(r, {'Key': 'k', 'Id': '1'}) : json(r, error, 400);
        await expectLater(
          send(repo()),
          throwsA(
            isA<VoicePushException>().having(
              (e) => e.message,
              'message',
              contains(text),
            ),
          ),
        );
      }

      await expectMessage({'code': 'P0001', 'message': 'not_member'}, '보호자만');
      await expectMessage({
        'code': 'P0001',
        'message': 'invalid_input',
      }, '다시 녹음해서');
      await expectMessage({'code': 'PGRST202', 'message': 'x'}, '준비 중');
      await expectMessage({'code': 'XX000', 'message': 'x'}, '잠시 뒤');
    });

    test('행 하나를 읽어 단계에 쓰는 시각과 보낸 사람을 받는다', () async {
      respond = (r) => json(r, [
        {
          'id': 'p1',
          'duration_ms': 12000,
          'play_after': '2026-12-24T01:05:02+00:00',
          'created_at': '2026-12-24T01:05:02+00:00',
          'delivered_at': '2026-12-24T01:05:03+00:00',
          'attempts': 1,
          'played_at': null,
          'heard_at': null,
          'failed_at': null,
          'member': {'display_name': '보호자1'},
        },
      ]);
      final p = await repo().fetch('p1');
      final q = sent.single.url.queryParameters;
      expect(sent.single.url.path, '/rest/v1/voice_pushes');
      expect(q['id'], 'eq.p1');
      expect(q['limit'], '1'); // maybeSingle이 아닌 목록으로 읽어야 표가 없을 때 PGRST205를 안다
      expect(q['select'], contains('member:members(display_name)'));
      expect(p.duration, const Duration(seconds: 12));
      expect(p.deliveredAt, DateTime.utc(2026, 12, 24, 1, 5, 3));
      expect((p.playedAt, p.attempts, p.by), (null, 1, '보호자1'));
      expect(
        p.statusAt(DateTime.utc(2026, 12, 24, 1, 6)),
        VoicePushStatus.delivered,
      );
    });

    test('표가 서버에 아직 없으면(PGRST205) 준비 중이라고 한다', () async {
      respond = (r) => json(r, {
        'code': 'PGRST205',
        'message': "Could not find the table 'public.voice_pushes'",
      }, 404);
      await expectLater(
        repo().fetch('p1'),
        throwsA(
          isA<VoicePushException>().having(
            (e) => e.message,
            'message',
            contains('준비 중'),
          ),
        ),
      );
    });

    test('없는 음성이면 찾지 못했다고 한다', () async {
      respond = (r) => json(r, []);
      await expectLater(
        repo().fetch('nope'),
        throwsA(isA<VoicePushException>()),
      );
    });
  });

  group('화면', () {
    late _Mic mic;
    late _Speaker speaker;
    late MockVoicePushRepository repo;
    late DateTime now;
    late ProviderContainer container;

    setUp(() {
      mic = _Mic();
      speaker = _Speaker();
      now = _kst(24, 10, 5);
      repo = MockVoicePushRepository(simulate: false, clock: () => now);
    });

    Future<dynamic> open(
      WidgetTester tester, {
      String location = Routes.voicePush,
      RegisteredHousehold? home = _home,
      double textScale = 1,
      LifeSettings? life,
    }) => pumpApp(
      tester,
      container = ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voicePushRepositoryProvider.overrideWithValue(repo),
          voicePushClockProvider.overrideWithValue(() => now),
          registeredHouseholdProvider.overrideWith((ref) async => home),
          if (life != null)
            lifeSettingsProvider('h1').overrideWith((ref) async => life),
        ],
      ),
      signedIn: true,
      location: location,
      textScale: textScale,
    );

    /// 홈으로 가 전달 상태 화면을 닫는다. 1초마다 읽기가 멈춰 남은 타이머가 없다.
    Future<void> close(WidgetTester tester) =>
        goTo(tester, container, Routes.home);

    Future<void> press(WidgetTester tester, String label) =>
        tap(tester, find.bySemanticsLabel(label));

    Future<void> record(
      WidgetTester tester,
      double seconds, {
      int level = 8000,
    }) async {
      await press(tester, '녹음 시작하기');
      mic.input.add(_pcm(seconds, level: level));
      await tester.pumpAndSettle();
    }

    Future<void> recordStop(
      WidgetTester tester,
      double seconds, {
      int level = 8000,
    }) async {
      await record(tester, seconds, level: level);
      if (find.bySemanticsLabel('녹음 멈추기').evaluate().isNotEmpty) {
        await press(tester, '녹음 멈추기');
      }
    }

    void leaveApp(WidgetTester tester) {
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    void returnToApp(WidgetTester tester) {
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
    }

    Future<String> sent() async => (await repo.send(
      householdId: 'h1',
      path: 'h1/x.wav',
      wav: Uint8List(0),
      duration: const Duration(seconds: 12),
    )).id;

    void update(
      String id, {
      DateTime? deliveredAt,
      DateTime? playedAt,
      DateTime? heardAt,
      DateTime? failedAt,
    }) {
      final p = repo.pushes[id]!;
      repo.pushes[id] = VoicePush(
        id: id,
        createdAt: p.createdAt,
        playAfter: p.playAfter,
        duration: p.duration,
        deliveredAt: deliveredAt ?? p.deliveredAt,
        playedAt: playedAt ?? p.playedAt,
        heardAt: heardAt ?? p.heardAt,
        failedAt: failedAt ?? p.failedAt,
        attempts: deliveredAt == null ? p.attempts : p.attempts + 1,
        by: p.by,
      );
    }

    /// 1초가 지나 다시 읽게 한다
    Future<void> tick(WidgetTester tester, [int seconds = 1]) async {
      for (var i = 0; i < seconds; i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
      }
    }

    testWidgets('홈의 "음성 보내기"가 녹음 화면을 연다', (tester) async {
      await pumpApp(tester, ProviderContainer(), signedIn: true);
      expect(find.text('전화 걸기'), findsOneWidget);
      await tap(tester, find.text('음성 보내기'));
      expect(find.text('어르신께 바로 들려드려요'), findsOneWidget);
    });

    testWidgets('낮에 녹음해 보내면 크기를 맞춰 올리고 전달 상태로 간다', (tester) async {
      await open(tester);
      expect(find.textContaining('하계동 E 기기에서 바로 재생돼요'), findsOneWidget);
      await record(tester, 3, level: 3000);
      expect(find.text('녹음 중'), findsOneWidget);
      expect(find.text('0:03'), findsOneWidget);
      await press(tester, '녹음 멈추기');
      expect(find.text('다 녹음했어요'), findsOneWidget);

      await tap(tester, find.text('보내기 전에 들어 보기'));
      expect(wavPeak(speaker.played.single), voicePushPeak);
      await tap(tester, find.text('그만 듣기'));

      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      final s = repo.sent.single;
      expect(s.householdId, 'h1');
      expect(
        s.path,
        matches(RegExp(r'^h1/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.wav$')),
      );
      expect((s.duration, s.playAfter), (const Duration(seconds: 3), null));
      expect(s.wav.length, 44 + 3 * 16000 * 2);
      expect(wavPeak(s.wav), voicePushPeak);
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      expect(find.text('기기가 받기를 기다리는 중'), findsOneWidget);

      // 뒤로 가면 녹음 화면이 아니라 홈이다
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('어르신께 바로 들려드려요'), findsNothing);
      expect(find.text('전화 걸기'), findsOneWidget);
    });

    testWidgets('30초가 되면 저절로 멈춘다', (tester) async {
      await open(tester);
      await record(tester, 31);
      expect(mic.stops, 1);
      expect(find.text('0:30'), findsOneWidget);
      expect(find.text('보내기'), findsOneWidget);
    });

    testWidgets('너무 짧거나 기기가 받지 않을 만큼 작으면 보내지 못한다', (tester) async {
      await open(tester);
      await recordStop(tester, 0.5);
      expect(find.text('너무 짧아요. 조금 더 길게 녹음해 주세요.'), findsOneWidget);
      expect(find.text('보내기'), findsNothing);

      await recordStop(tester, 2, level: voiceMinPeak - 1);
      expect(find.textContaining('소리가 너무 작아요'), findsOneWidget);
      expect(find.text('보내기'), findsNothing);

      // 작지만 받을 수 있는 소리는 키워서 보낸다고 알린다
      await recordStop(tester, 2, level: voiceMinPeak);
      expect(find.textContaining('크게 키워서 보내지만'), findsOneWidget);
      await tap(tester, find.text('보내기'));
      expect(wavPeak(repo.sent.single.wav), voicePushPeak);
      await close(tester);
    });

    testWidgets('밤에는 언제 틀지 묻고, 기본은 다음 날 아침 7시다', (tester) async {
      now = _kst(24, 23, 10);
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsOneWidget);
      expect(find.text('내일 아침 7시에 기기에서 재생돼요'), findsOneWidget);
      await tap(tester, find.text('아침 7시에 틀기로 보내기'));
      expect(repo.sent.single.playAfter, _kst(25, 7));
      expect(find.text('아침 7시에 틀어 드려요'), findsOneWidget);
      expect(find.text('하계동 E 기기에서 내일 아침 7시에 재생돼요'), findsOneWidget);
      // 아침까지 바뀌지 않으므로 다시 읽지 않는다
      final reads = repo.fetches;
      await tick(tester, 3);
      expect(repo.fetches, reads);
    });

    const late = LifeSettings(nightFrom: 23 * 60, nightTo: 6 * 60 + 30);

    testWidgets('가구가 아직 안 주무시는 시간(22:30, 주무시는 시간 23:00~)이면 묻지 않고 바로 튼다', (
      tester,
    ) async {
      now = _kst(24, 22, 30); // 기본(22~7시)으로는 밤이다
      await open(tester, life: late);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      expect(repo.sent.single.playAfter, isNull);
      await close(tester);
    });

    testWidgets('가구의 주무시는 시간이면 묻고, 일어나시는 시각(06:30)에 튼다', (tester) async {
      now = _kst(24, 23, 30);
      await open(tester, life: late);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.text('내일 아침 6시 30분에 기기에서 재생돼요'), findsOneWidget);
      await tap(tester, find.text('아침 6시 30분에 틀기로 보내기'));
      expect(repo.sent.single.playAfter, _kst(25, 6, 30));
      expect(find.text('아침 6시 30분에 틀어 드려요'), findsOneWidget);
      expect(find.text('아침 6시 30분을 기다리는 중'), findsOneWidget);
      await close(tester);
    });

    testWidgets('밤인지는 홈에 보이는 집이 아니라 받을 집의 생활 시간으로 정한다', (tester) async {
      now = _kst(24, 22, 30);
      final asked = <String>[];
      container = ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voicePushRepositoryProvider.overrideWithValue(repo),
          voicePushClockProvider.overrideWithValue(() => now),
          registeredHouseholdProvider.overrideWith((ref) async => _home),
          lifeSettingsProvider.overrideWith((ref, id) async {
            asked.add(id);
            return id == 'h3' ? late : LifeSettings.defaults;
          }),
        ],
      );
      final router = await pumpApp(tester, container, signedIn: true);
      asked.clear();
      const tapped = RegisteredHousehold(householdId: 'h3', alias: '상계동 G');
      unawaited(router.push(Routes.voicePush, extra: tapped));
      await tester.pumpAndSettle();
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(asked, contains('h3'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      expect(repo.sent.single.householdId, 'h3');
      await close(tester);
    });

    /// 생활 시간 읽기를 [read]로 바꿔 녹음까지 한다
    Future<void> recordWith(
      WidgetTester tester,
      Future<LifeSettings> Function() read,
    ) async {
      await pumpApp(
        tester,
        container = ProviderContainer(
          retry: (_, _) => null,
          overrides: [
            voiceRecorderProvider.overrideWithValue(() => mic),
            voicePlayerProvider.overrideWithValue(() => speaker),
            voicePushRepositoryProvider.overrideWithValue(repo),
            voicePushClockProvider.overrideWithValue(() => now),
            registeredHouseholdProvider.overrideWith((ref) async => _home),
            lifeSettingsProvider('h1').overrideWith((ref) => read()),
          ],
        ),
        signedIn: true,
        location: Routes.voicePush,
      );
      await recordStop(tester, 2);
    }

    testWidgets('미리 읽은 생활 시간이 실패했으면 보낼 때 다시 읽는다', (tester) async {
      now = _kst(24, 22, 30);
      var fail = true;
      await recordWith(
        tester,
        () async => fail ? throw Exception('offline') : late,
      );
      fail = false;
      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      expect(repo.sent, hasLength(1));
      await close(tester);
    });

    testWidgets('생활 시간을 3초 안에 읽지 못하면 기본 22~7시로 묻는다', (tester) async {
      now = _kst(24, 22, 30);
      await recordWith(tester, () => Completer<LifeSettings>().future);
      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsOneWidget);
      expect(repo.sent, isEmpty);
    });

    testWidgets('다시 읽기가 실패해도 받아 둔 생활 시간으로 정한다', (tester) async {
      now = _kst(24, 22, 30); // 기본으로는 밤, 이 집은 아직 아니다
      var fail = false;
      await recordWith(
        tester,
        () async => fail ? throw Exception('offline') : late,
      );
      fail = true;
      container.invalidate(lifeSettingsProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('보내기'));
      expect(find.text('주무시는 시간이에요. 언제 틀까요?'), findsNothing);
      expect(repo.sent, hasLength(1));
      await close(tester);
    });

    testWidgets('생활 시간을 읽는 동안 나가려 하면 보내지 않는다', (tester) async {
      now = _kst(24, 10);
      final life = Completer<LifeSettings>();
      await recordWith(tester, () => life.future);
      await tap(tester, find.text('보내기'));
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      life.complete(LifeSettings.defaults);
      await tester.pumpAndSettle();
      expect(repo.sent, isEmpty);
      await tap(tester, find.text('머무르기'));
      await tap(tester, find.text('보내기'));
      expect(repo.sent, hasLength(1));
      await close(tester);
    });

    testWidgets('글자 2배여도 "아침 6시 30분" 시트와 전달 상태가 넘치지 않는다', (tester) async {
      now = _kst(24, 23, 30);
      await open(tester, life: late, textScale: 2);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('아침 6시 30분에 틀기로 보내기'));
      expect(find.text('아침 6시 30분에 틀어 드려요'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester);
    });

    testWidgets('밤에 "지금 바로 틀기"를 고르면 바로 틀고, 시트를 닫으면 보내지 않는다', (tester) async {
      now = _kst(25, 1);
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.text('오늘 아침 7시에 기기에서 재생돼요'), findsOneWidget);
      await tester.tapAt(const Offset(180, 40)); // 시트 바깥
      await tester.pumpAndSettle();
      expect(repo.sent, isEmpty);
      expect(find.text('보내기'), findsOneWidget);

      await tap(tester, find.text('보내기'));
      await tap(tester, find.text('지금 바로 틀기'));
      expect(find.text('지금 바로 틀기로 보내기'), findsOneWidget);
      await tap(tester, find.text('지금 바로 틀기로 보내기'));
      expect(repo.sent.single.playAfter, isNull);
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('보내지 못하면 알리고, 다시 누르면 같은 파일로 보낸다', (tester) async {
      repo.error = TimeoutException('slow');
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.textContaining('인터넷 연결을 확인'), findsOneWidget);
      repo.error = const VoicePushException('이 가구의 보호자만 음성을 보낼 수 있어요.');
      await tap(tester, find.text('보내기'));
      expect(find.text('이 가구의 보호자만 음성을 보낼 수 있어요.'), findsOneWidget);
      repo.error = null;
      await tap(tester, find.text('보내기'));
      expect(repo.sent, hasLength(3));
      expect(repo.sent.first.path, repo.sent.last.path);
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('다시 녹음하면 새 파일로 보낸다', (tester) async {
      repo.error = Exception('offline');
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      await tap(tester, find.text('다시 녹음'));
      mic.input.add(_pcm(3));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
      repo.error = null;
      await tap(tester, find.text('보내기'));
      expect(repo.sent.first.path, isNot(repo.sent.last.path));
      expect(repo.sent.last.duration, const Duration(seconds: 3));
      await close(tester);
    });

    testWidgets('홈에서 누른 집으로 보내고, 그 사이 다른 집이 급해져도 바뀌지 않는다', (tester) async {
      var shown = _home;
      final c = container = ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voicePushRepositoryProvider.overrideWithValue(repo),
          voicePushClockProvider.overrideWithValue(() => now),
          registeredHouseholdProvider.overrideWith((ref) async => shown),
        ],
      );
      final router = await pumpApp(tester, c, signedIn: true);
      const tapped = RegisteredHousehold(householdId: 'h3', alias: '상계동 G');
      unawaited(router.push(Routes.voicePush, extra: tapped));
      await tester.pumpAndSettle();
      await recordStop(tester, 2);
      shown = const RegisteredHousehold(householdId: 'h2', alias: '하계동 F');
      c.invalidate(registeredHouseholdProvider);
      await tester.pumpAndSettle();
      expect(find.textContaining('상계동 G 기기에서'), findsOneWidget);
      repo.error = TimeoutException('slow');
      await tap(tester, find.text('보내기'));
      repo.error = null;
      await tap(tester, find.text('보내기'));
      expect({for (final s in repo.sent) s.householdId}, {'h3'});
      expect(repo.sent.first.path, repo.sent.last.path);
      expect(find.textContaining('상계동 G 기기가 받으면'), findsOneWidget);
      await close(tester);
    });

    testWidgets('가구를 받지 못하고 열렸으면 처음 보인 집으로 고정한다', (tester) async {
      var shown = _home;
      final c = container = ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voicePushRepositoryProvider.overrideWithValue(repo),
          voicePushClockProvider.overrideWithValue(() => now),
          registeredHouseholdProvider.overrideWith((ref) async => shown),
        ],
      );
      await pumpApp(tester, c, signedIn: true, location: Routes.voicePush);
      await recordStop(tester, 2);
      shown = const RegisteredHousehold(householdId: 'h2', alias: '하계동 F');
      c.invalidate(registeredHouseholdProvider);
      await tester.pumpAndSettle();
      await tap(tester, find.text('보내기'));
      expect(repo.sent.single.householdId, 'h1');
      await close(tester);
    });

    testWidgets('보내지 않은 녹음은 뒤로 가기 전에 묻는다', (tester) async {
      await open(tester);
      await recordStop(tester, 2);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.text('보내기'), findsOneWidget);
      await tap(tester, find.byTooltip('뒤로'));
      await tap(tester, find.text('나가기'));
      expect(find.text('전화 걸기'), findsOneWidget);
      expect(repo.sent, isEmpty);
    });

    testWidgets('보내는 중에 나가려 하면 묻고, 그 사이 끝나면 전달 상태로 간다', (tester) async {
      repo.sending = Completer<void>();
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('아직 보내고 있어요'), findsOneWidget);
      repo.sending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('아직 보내고 있어요'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('보내는 동안 연 알림을 바꾸지 않고, 돌아오면 전달 상태로 간다', (tester) async {
      repo.sending = Completer<void>();
      final router = await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      unawaited(router.push(Routes.alertDetail('a-101')));
      await tester.pumpAndSettle();
      repo.sending!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      await close(tester);
    });

    Future<void> closeAlert(WidgetTester tester) async {
      await tap(tester, find.text('외출·병원 등 답 고르고 알림 닫기'));
      await tap(tester, find.text('이 답으로 알림 닫기'));
    }

    testWidgets('녹음 위에 연 알림을 닫아도 녹음이 남아 있다', (tester) async {
      final router = await open(tester, location: Routes.home);
      await tap(tester, find.text('음성 보내기'));
      await recordStop(tester, 2);
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      await closeAlert(tester);
      expect(find.byType(AlertDetailScreen), findsNothing);
      expect(find.text('알림을 닫았어요.'), findsOneWidget);
      expect(find.text('보내기'), findsOneWidget);
    });

    testWidgets('보내는 중에 연 알림을 닫으면 전달 상태로 간다', (tester) async {
      repo.sending = Completer<void>();
      final router = await open(tester, location: Routes.home);
      await tap(tester, find.text('음성 보내기'));
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      repo.sending!.complete();
      await tester.pumpAndSettle();
      await closeAlert(tester);
      expect(find.text('기기가 받기를 기다리는 중'), findsOneWidget);
      await close(tester);
    });

    testWidgets('보냈는지 모르면 나갈 때 보내지 않았다고 하지 않는다', (tester) async {
      repo.error = TimeoutException('slow');
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      await closeMessage(tester);
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('보냈는지 확인하지 않고 나갈까요?'), findsOneWidget);
      expect(find.textContaining('보내지 않은 목소리'), findsNothing);
    });

    testWidgets('재생을 확인하지 못했으면 전화를 걸 수 있다', (tester) async {
      final id = await sent();
      update(id, deliveredAt: now);
      now = now.add(const Duration(hours: 25));
      final router = await open(tester);
      unawaited(router.push(Routes.voicePushSent(id), extra: _home));
      await tester.pumpAndSettle();
      expect(find.text('재생했는지 확인하지 못했어요'), findsOneWidget);
      await tap(tester, find.text('전화 걸기'));
      expect(find.textContaining('전화번호'), findsWidgets);
    });

    testWidgets('녹음 중에 다른 앱으로 가면 거기까지 녹음한다', (tester) async {
      await open(tester);
      await record(tester, 2);
      leaveApp(tester);
      returnToApp(tester);
      await tester.pumpAndSettle();
      expect(mic.stops, 1);
      expect(find.text('보내기'), findsOneWidget);
    });

    testWidgets('마이크가 켜지는 사이에 앱을 떠나면 녹음하지 않는다', (tester) async {
      await open(tester);
      mic.opening = Completer<void>();
      await press(tester, '녹음 시작하기');
      leaveApp(tester);
      mic.opening!.complete();
      await tester.pump();
      returnToApp(tester);
      await tester.pumpAndSettle();
      expect(mic.stops, 1);
      expect(mic.input.hasListener, isFalse);
      expect(find.text('눌러서 녹음하기'), findsOneWidget);
    });

    testWidgets('마이크가 끊기면 거기까지 쓰고, 짧은 새 녹음은 앞 녹음을 지우지 않는다', (tester) async {
      await open(tester);
      await record(tester, 3);
      unawaited(mic.input.close());
      await tester.pumpAndSettle();
      expect(find.text('다 녹음했어요'), findsOneWidget);
      await tap(tester, find.text('다시 녹음'));
      mic.input.add(_pcm(0.3));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
      expect(find.textContaining('앞서 녹음한 목소리는 그대로'), findsOneWidget);
      await tap(tester, find.text('보내기'));
      expect(repo.sent.single.duration, const Duration(seconds: 3));
      await close(tester);
    });

    testWidgets('고르는 사이 7시가 지나도 시트에 보인 아침으로 보낸다', (tester) async {
      now = _kst(25, 6, 59);
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      now = _kst(25, 7, 0, 10);
      await tap(tester, find.text('아침 7시에 틀기로 보내기'));
      expect(repo.sent.single.playAfter, _kst(25, 7));
      await close(tester);
    });

    testWidgets('앞서 누른 보내기가 이미 됐으면 그렇다고 알린다', (tester) async {
      repo.already = true;
      await open(tester);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.textContaining('이미 됐어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('마이크 권한이 없으면 위쪽에 알리고, 설정 열기로 앱 설정을 연다', (tester) async {
      final pages = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(systemSettingsChannel, (call) async {
        pages.add(call.method);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(systemSettingsChannel, null),
      );
      mic.allowed = false;
      await open(tester);
      await press(tester, '녹음 시작하기');
      final notice = find.textContaining('마이크 권한');
      expect(notice, findsOneWidget);
      expect(tester.getRect(notice).bottom, lessThan(800 / 4));
      await tap(tester, find.text('설정 열기'));
      expect(pages, ['app']);
      expect(notice, findsNothing);
    });

    testWidgets('가구가 없으면 보내지 않고 등록하라고 한다', (tester) async {
      await open(tester, home: null);
      await recordStop(tester, 2);
      await tap(tester, find.text('보내기'));
      expect(find.text('기기를 먼저 등록해 주세요.'), findsOneWidget);
      expect(repo.sent, isEmpty);
    });

    testWidgets('1초마다 다시 읽어 받음 → 재생 → 들으셨어요를 보이고 거기서 멈춘다', (tester) async {
      final id = await sent();
      await open(tester, location: Routes.voicePushSent(id));
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);

      update(id, deliveredAt: now.add(const Duration(seconds: 1)));
      await tick(tester);
      expect(find.text('기기가 받았어요'), findsOneWidget);
      expect(find.text('기기가 받음'), findsOneWidget);
      expect(find.text('재생하는 중'), findsOneWidget);

      update(id, playedAt: now.add(const Duration(seconds: 1)));
      await tick(tester);
      expect(find.text('음성을 틀어 드렸어요'), findsOneWidget);
      expect(find.text('하계동 E 기기에서 재생했어요'), findsOneWidget);
      expect(find.text('재생 끝'), findsOneWidget);
      expect(find.text('어르신 버튼 기다리는 중'), findsOneWidget);

      update(id, heardAt: now.add(const Duration(seconds: 1)));
      await tick(tester);
      expect(find.text('어르신이 들으셨어요'), findsOneWidget);
      expect(find.text('들으셨어요'), findsOneWidget);
      final reads = repo.fetches;
      await tick(tester, 3);
      expect(repo.fetches, reads);

      await tap(tester, find.text('홈으로'));
      expect(find.text('전화 걸기'), findsOneWidget);
    });

    testWidgets('2분이 지나면 멈추고, "다시 확인하기"나 앱으로 돌아오면 다시 본다', (tester) async {
      final id = await sent();
      await open(tester, location: Routes.voicePushSent(id));
      await tick(tester, 121);
      expect(find.textContaining('24시간 안에 연결되면 틀어요'), findsOneWidget);
      final reads = repo.fetches;
      await tick(tester, 3);
      expect(repo.fetches, reads);

      update(id, deliveredAt: now);
      await tap(tester, find.text('다시 확인하기'));
      expect(find.text('기기가 받았어요'), findsOneWidget);
      expect(find.textContaining('2분이 지나'), findsNothing);
      await tick(tester);
      expect(repo.fetches, greaterThan(reads + 1));

      await tick(tester, 121);
      final stopped = repo.fetches;
      leaveApp(tester);
      returnToApp(tester);
      await tester.pumpAndSettle();
      expect(repo.fetches, stopped + 1);

      // 지켜보던 중에 앱을 오래 떠났다 와도 처음부터 다시 본다
      leaveApp(tester);
      now = now.add(const Duration(minutes: 5));
      returnToApp(tester);
      await tester.pumpAndSettle();
      await tick(tester, 2);
      expect(find.textContaining('2분이 지나'), findsNothing);
      await close(tester);
    });

    testWidgets('다시 읽기가 실패하면 받아 둔 단계를 두고 알린다', (tester) async {
      final id = await sent();
      await open(tester, location: Routes.voicePushSent(id));
      repo.error = Exception('offline');
      await tick(tester);
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      expect(find.textContaining('새로 불러오지 못했어요'), findsOneWidget);
      repo.error = null;
      update(id, deliveredAt: now);
      await tick(tester);
      expect(find.textContaining('새로 불러오지 못했어요'), findsNothing);
      expect(find.text('기기가 받았어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('읽지 못하는 동안에는 끝났다고 정하지 않고, 통신이 돌아오면 이어서 본다', (tester) async {
      final id = await sent();
      update(id, deliveredAt: now, playedAt: now);
      await open(tester, location: Routes.voicePushSent(id));
      repo.error = Exception('offline');
      await tick(tester, 45);
      expect(find.textContaining('새로 불러오지 못했어요'), findsOneWidget);
      expect(find.text('버튼 소식을 확인하지 못했어요'), findsOneWidget);
      expect(find.text('버튼은 누르지 않으셨어요'), findsNothing);
      update(id, heardAt: now);
      repo.error = null;
      await tick(tester);
      expect(find.text('어르신이 들으셨어요'), findsOneWidget);
    });

    testWidgets('앱으로 돌아온 첫 읽기가 실패해도 이어서 지켜본다', (tester) async {
      final id = await sent();
      await open(tester, location: Routes.voicePushSent(id));
      repo.error = Exception('offline');
      leaveApp(tester);
      returnToApp(tester);
      await tester.pump();
      await tester.pump();
      expect(find.text('음성을 보내고 있어요'), findsOneWidget);
      repo.error = null;
      update(id, deliveredAt: now);
      await tick(tester);
      expect(find.text('기기가 받았어요'), findsOneWidget);
      await close(tester);
    });

    testWidgets('아침 대기를 켜 둔 채 7시가 지나면 다시 확인할 수 있다', (tester) async {
      now = _kst(25, 6, 58);
      final id = (await repo.send(
        householdId: 'h1',
        path: 'h1/x.wav',
        wav: Uint8List(0),
        duration: const Duration(seconds: 12),
        playAfter: _kst(25, 7),
      )).id;
      await open(tester, location: Routes.voicePushSent(id));
      expect(find.text('아침 7시에 틀어 드려요'), findsOneWidget);
      now = _kst(25, 7, 1);
      update(id, deliveredAt: now, playedAt: now, heardAt: now);
      await tap(tester, find.text('다시 확인하기'));
      expect(find.text('어르신이 들으셨어요'), findsOneWidget);
    });

    testWidgets('처음 읽지 못하면 까닭과 다시 확인하기를 보인다', (tester) async {
      await open(tester, location: Routes.voicePushSent('nope'));
      expect(find.text('보낸 음성을 찾지 못했어요.'), findsOneWidget);
      expect(find.text('다시 확인하기'), findsOneWidget);
    });

    testWidgets('실패하거나 못 틀었으면 다시 녹음해서 보내게 한다', (tester) async {
      final id = await sent();
      update(id, deliveredAt: now, failedAt: now);
      final old = await sent();
      final router = await open(tester, location: Routes.voicePushSent(id));
      expect(find.text('재생하지 못했어요'), findsOneWidget);
      await tap(tester, find.text('다시 녹음해서 보내기'));
      expect(find.text('어르신께 바로 들려드려요'), findsOneWidget);

      now = now.add(const Duration(hours: 25));
      router.go(Routes.voicePushSent(old));
      await tester.pumpAndSettle();
      expect(find.text('못 틀었어요'), findsOneWidget);
      expect(find.text('다시 녹음해서 보내기'), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('넘치지 않는다: ${size.width.toInt()} 글자 $scale배', (
          tester,
        ) async {
          now = _kst(24, 23);
          final router = await open(tester, textScale: scale);
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await recordStop(tester, 2, level: voiceMinPeak);
          expect(tester.takeException(), isNull);
          await tap(tester, find.text('보내기'));
          expect(tester.takeException(), isNull);
          await tap(tester, find.text('지금 바로 틀기'));
          await tap(tester, find.text('지금 바로 틀기로 보내기'));
          expect(tester.takeException(), isNull);
          final p = repo.pushes.keys.single;
          update(
            p,
            deliveredAt: now,
            playedAt: now.add(const Duration(seconds: 1)),
          );
          router.go(Routes.voicePushSent(p));
          await tick(tester);
          expect(find.text('어르신 버튼 기다리는 중'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await close(tester);
        });
      }
    }
  });
}
