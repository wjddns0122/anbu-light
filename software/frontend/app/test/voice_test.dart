// 가족 음성(F9): WAV 만들기, 올리기 요청, 녹음 화면의 모든 단계
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:anbu_guardian/core/router/app_router.dart';
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/features/device_registration/domain/registration_models.dart';
import 'package:anbu_guardian/features/device_registration/presentation/registration_providers.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:anbu_guardian/features/voice/data/supabase_voice_repository.dart';
import 'package:anbu_guardian/features/voice/domain/voice_audio.dart';
import 'package:anbu_guardian/features/voice/domain/voice_models.dart';
import 'package:anbu_guardian/features/voice/domain/voice_recording.dart';
import 'package:anbu_guardian/features/voice/domain/voice_repository.dart';
import 'package:anbu_guardian/features/voice/presentation/voice_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'helpers.dart';

/// 크기가 [level]인 소리 [seconds]초
Uint8List _pcm(double seconds, {int rate = 16000, int level = 8000}) {
  final n = (rate * seconds).round();
  final d = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    d.setInt16(i * 2, level, Endian.little);
  }
  return d.buffer.asUint8List();
}

class _Mic implements VoiceRecorder {
  bool allowed = true;
  Object? startError;
  int rate = 16000;
  int starts = 0;
  int stops = 0;
  bool disposed = false;

  /// 켜지는 데 걸리는 시간 (블루투스 마이크 등)
  Completer<void>? opening;
  late StreamController<Uint8List> input;

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<VoiceInput> start() async {
    if (startError case final e?) throw e;
    starts++;
    await opening?.future;
    input = StreamController();
    return VoiceInput(sampleRate: rate, pcm: input.stream);
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> dispose() async => disposed = true;
}

class _Speaker implements VoicePlayer {
  final played = <Uint8List>[];
  Completer<void>? _done;

  bool get isPlaying => _done?.isCompleted == false;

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

class _Repo implements VoiceRepository {
  final saved = <(String, String, int, Duration)>[];
  Object? error;
  Object? readError;
  List<VoiceMessage> messages = [];
  Completer<Uint8List>? file;
  Completer<void>? saving;

  @override
  Future<List<VoiceMessage>> fetchMessages(String householdId) async {
    if (readError case final e?) throw e;
    return messages;
  }

  @override
  Future<Uint8List> download(String path) async {
    if (error case final e?) throw e;
    if (file case final f?) return f.future;
    return (VoiceRecording(16000)..add(_pcm(2))).toWav();
  }

  @override
  Future<void> save({
    required String householdId,
    required String path,
    required Uint8List wav,
    required Duration duration,
  }) async {
    saved.add((householdId, path, wav.length, duration));
    await saving?.future;
    if (error case final e?) throw e;
  }
}

const _home = RegisteredHousehold(householdId: 'h1', alias: '하계동 E');

void main() {
  group('녹음한 소리', () {
    test('16 kHz 모노 16비트 WAV로 만든다', () {
      final r = VoiceRecording(16000)..add(_pcm(1.5));
      final wav = r.toWav();
      final d = ByteData.sublistView(wav);
      expect(r.duration, const Duration(milliseconds: 1500));
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(d.getUint32(4, Endian.little), wav.length - 8);
      expect(ascii.decode(wav.sublist(8, 16)), 'WAVEfmt ');
      expect(d.getUint16(20, Endian.little), 1);
      expect(d.getUint16(22, Endian.little), 1);
      expect(d.getUint32(24, Endian.little), 16000);
      expect(d.getUint32(28, Endian.little), 32000);
      expect(d.getUint16(34, Endian.little), 16);
      expect(ascii.decode(wav.sublist(36, 40)), 'data');
      expect(d.getUint32(40, Endian.little), 48000);
      expect(wav.length, 44 + 48000);
      expect(d.getInt16(44, Endian.little), 8000);
    });

    test('20초를 넘은 소리는 버려서 서버 한도(655,360바이트, 20000ms)를 지킨다', () {
      for (final rate in [16000, 44100]) {
        final r = VoiceRecording(rate)
          ..add(_pcm(19, rate: rate))
          ..add(_pcm(5, rate: rate));
        expect(r.isFull, isTrue);
        expect(r.duration, voiceLimit);
        expect(r.toWav().length, 640044);
      }
    });

    test('44.1 kHz로 녹음돼도 길이와 크기를 지켜 16 kHz로 바꾼다', () {
      final r = VoiceRecording(44100)..add(_pcm(2, rate: 44100, level: -5000));
      final wav = r.toWav();
      expect(wav.length, 44 + 64000);
      final d = ByteData.sublistView(wav);
      expect(d.getInt16(44, Endian.little), -5000);
      expect(d.getInt16(wav.length - 2, Endian.little), -5000);
    });

    test('조각이 샘플 가운데서 잘려도 이어 붙인다', () {
      final bytes = _pcm(0.1, level: 1234);
      final r = VoiceRecording(16000)
        ..add(bytes.sublist(0, 101))
        ..add(bytes.sublist(101, 102))
        ..add(bytes.sublist(102));
      expect(r.toWav(), (VoiceRecording(16000)..add(bytes)).toWav());
    });

    test('파형은 채운 만큼만 보이고, 너무 작은 소리를 가른다', () {
      final r = VoiceRecording(16000)..add(_pcm(10));
      final levels = r.levels(10);
      expect(levels.take(5), everyElement(greaterThan(0.4)));
      expect(levels.skip(5), everyElement(0));
      expect(r.filledBars(10), 5);
      expect(r.isQuiet, isFalse);
      expect((VoiceRecording(16000)..add(_pcm(2, level: 20))).isQuiet, isTrue);
      expect(wavLevels(r.toWav(), 4), everyElement(greaterThan(0.4)));
      expect(wavLevels(Uint8List(10), 3), [0, 0, 0]);
    });

    test('기기가 재는 것처럼 저장할 WAV에서 가장 큰 소리를 잰다', () {
      expect(wavPeak((VoiceRecording(16000)..add(_pcm(2))).toWav()), 8000);
      expect(
        wavPeak((VoiceRecording(16000)..add(_pcm(2, level: -99))).toWav()),
        99,
      );
      expect(
        wavPeak((VoiceRecording(16000)..add(_pcm(2, level: -32768))).toWav()),
        32768,
      );
      // 44.1 kHz는 줄이면서 평균하므로 저장한 WAV로 잰다
      final resampled = VoiceRecording(44100)
        ..add(_pcm(2, rate: 44100, level: 300));
      expect(wavPeak(resampled.toWav()), 300);
      expect(wavPeak(Uint8List(10)), 0);
    });
  });

  test('기기가 받지 않을 만큼 작은 소리를 가르고, 파일 길이를 안다', () {
    final loud = (VoiceRecording(16000)..add(_pcm(2, level: -100))).toWav();
    final silent = (VoiceRecording(16000)..add(_pcm(2, level: 99))).toWav();
    expect((isSilentWav(loud), isSilentWav(silent)), (false, true));
    expect(wavDuration(loud), const Duration(seconds: 2));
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
    SupabaseVoiceRepository repo() {
      sent = [];
      return SupabaseVoiceRepository(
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

    Future<void> save(SupabaseVoiceRepository r) => r.save(
      householdId: 'h1',
      path: 'h1/a.wav',
      wav: Uint8List(50),
      duration: const Duration(milliseconds: 1500),
    );

    test('파일을 올린 뒤 음성으로 남긴다', () async {
      respond = (r) => r.url.path.contains('/storage/')
          ? json(r, {'Key': 'voice/h1/a.wav', 'Id': '1'})
          : json(r, {'version': 1});
      await save(repo());
      expect(sent.first.url.path, endsWith('/object/voice/h1/a.wav'));
      expect(sent.first.method, 'POST');
      expect(latin1.decode(sent.first.bodyBytes), contains('audio/wav'));
      expect(sent.last.url.path, '/rest/v1/rpc/add_voice_message');
      expect(jsonDecode(sent.last.body), {
        'p_household_id': 'h1',
        'p_storage_path': 'h1/a.wav',
        'p_duration_ms': 1500,
      });
    });

    test('다시 눌렀을 때 파일이 이미 있으면 이어서 남긴다', () async {
      respond = (r) => r.url.path.contains('/storage/')
          ? json(r, {
              'statusCode': '409',
              'error': 'Duplicate',
              'message': 'The resource already exists',
            }, 400)
          : json(r, {'version': 1});
      await save(repo());
      expect(sent.last.url.path, endsWith('add_voice_message'));
    });

    test('올리지 못하면 남기지 않고 알린다', () async {
      respond = (r) => json(r, {
        'statusCode': '403',
        'error': 'Unauthorized',
        'message': 'new row violates row-level security policy',
      }, 400);
      await expectLater(save(repo()), throwsA(isA<VoiceException>()));
      expect(sent.where((r) => r.url.path.contains('/rpc/')), isEmpty);
    });

    test('보호자가 아니면 까닭을 알린다', () async {
      respond = (r) => r.url.path.contains('/storage/')
          ? json(r, {'Key': 'k', 'Id': '1'})
          : json(r, {'code': 'P0001', 'message': 'not_guardian'}, 400);
      await expectLater(
        save(repo()),
        throwsA(
          isA<VoiceException>().having(
            (e) => e.message,
            'message',
            contains('보호자만'),
          ),
        ),
      );
    });

    test('번호가 큰 것부터 읽고, 비어 있는 값도 받는다', () async {
      respond = (r) => json(r, [
        {
          'storage_path': 'h1/b.wav',
          'duration_ms': 6000,
          'created_at': '2026-12-24T01:00:00Z',
          'member': {'display_name': '보호자1'},
        },
        {
          'storage_path': 'h1/a.wav',
          'duration_ms': null,
          'created_at': '2026-12-23T01:00:00Z',
          'member': null,
        },
      ]);
      final list = await repo().fetchMessages('h1');
      final q = sent.single.url.queryParameters;
      expect(q['household_id'], 'eq.h1');
      expect(q['order'], startsWith('version.desc'));
      expect((list.first.path, list.first.by), ('h1/b.wav', '보호자1'));
      expect((list.last.duration, list.last.by), (null, null));
    });
  });

  group('녹음 화면', () {
    late _Mic mic;
    late _Speaker speaker;
    late _Repo repo;

    Future<dynamic> open(
      WidgetTester tester, {
      String location = Routes.registerVoice,
      RegisteredHousehold? home = _home,
      String Function()? shownHome,
      double textScale = 1,
    }) => pumpApp(
      tester,
      ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voiceRepositoryProvider.overrideWithValue(repo),
          registeredHouseholdProvider.overrideWith((ref) async => home),
          if (shownHome != null)
            homeStateProvider.overrideWith(
              (ref) => const MockHomeRepository().fetchHome(shownHome()),
            ),
        ],
      ),
      signedIn: true,
      location: location,
      textScale: textScale,
    );

    setUp(() {
      mic = _Mic();
      speaker = _Speaker();
      repo = _Repo();
    });

    Future<void> press(WidgetTester tester, String label) =>
        tap(tester, find.bySemanticsLabel(label));

    Future<void> record(WidgetTester tester, double seconds) async {
      await press(tester, '녹음 시작하기');
      mic.input.add(_pcm(seconds));
      await tester.pumpAndSettle();
    }

    testWidgets('녹음하고 들어 본 뒤 저장하면 등록 완료로 간다', (tester) async {
      final router = await open(tester);
      expect(find.text('녹음 중'), findsNothing);
      await record(tester, 3);
      expect(find.text('녹음 중'), findsOneWidget);
      expect(find.text('0:03'), findsOneWidget);
      await press(tester, '녹음 멈추기');
      expect(mic.stops, 1);

      await tap(tester, find.text('들어 보기'));
      expect(speaker.played.single.length, 44 + 96000);
      await tap(tester, find.text('그만 듣기'));
      expect(find.text('들어 보기'), findsOneWidget);

      await tap(tester, find.text('이 목소리로 저장'));
      final (house, path, size, duration) = repo.saved.single;
      expect(house, 'h1');
      expect(
        path,
        matches(RegExp(r'^h1/[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\.wav$')),
      );
      expect((size, duration), (44 + 96000, const Duration(seconds: 3)));
      expect(locationOf(router), Routes.registerDone);
      expect(mic.disposed, isTrue);
    });

    testWidgets('20초가 되면 저절로 멈춘다', (tester) async {
      await open(tester);
      await record(tester, 21);
      expect(mic.stops, 1);
      expect(find.text('이 목소리로 저장'), findsOneWidget);
      expect(find.text('0:20'), findsOneWidget);
    });

    testWidgets('저장하지 못하면 알리고, 다시 누르면 같은 파일로 보낸다', (tester) async {
      repo.error = Exception('network');
      await open(tester);
      await record(tester, 2);
      await press(tester, '녹음 멈추기');
      await tap(tester, find.text('이 목소리로 저장'));
      expect(find.textContaining('인터넷 연결을 확인'), findsOneWidget);
      repo.error = null;
      await tap(tester, find.text('이 목소리로 저장'));
      expect(repo.saved, hasLength(2));
      expect(repo.saved.first.$2, repo.saved.last.$2);
    });

    testWidgets('다시 녹음하면 새 파일로 보낸다', (tester) async {
      repo.error = Exception('network');
      await open(tester);
      await record(tester, 2);
      await press(tester, '녹음 멈추기');
      await tap(tester, find.text('이 목소리로 저장'));
      await tap(tester, find.text('다시 녹음하기'));
      mic.input.add(_pcm(3));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
      await tap(tester, find.text('이 목소리로 저장'));
      expect(repo.saved.first.$2, isNot(repo.saved.last.$2));
      expect(repo.saved.last.$4, const Duration(seconds: 3));
    });

    testWidgets('권한이 없거나 시작하지 못하면 알리고 다시 누를 수 있다', (tester) async {
      mic.allowed = false;
      await open(tester);
      await press(tester, '녹음 시작하기');
      expect(find.textContaining('마이크 권한'), findsOneWidget);
      expect(find.text('설정 열기'), findsOneWidget);
      // 안내는 위쪽에 떠서, 떠 있는 동안에도 녹음 버튼을 다시 누를 수 있다
      expect(
        tester.getRect(find.textContaining('마이크 권한')).bottom,
        lessThan(800 / 4),
      );
      mic
        ..allowed = true
        ..startError = Exception('busy');
      await press(tester, '녹음 시작하기');
      expect(find.textContaining('녹음을 시작하지 못했어요'), findsOneWidget);
      mic.startError = null;
      await record(tester, 2);
      expect(find.text('녹음 중'), findsOneWidget);
    });

    Future<void> recordStop(
      WidgetTester tester,
      double seconds, {
      int level = 8000,
    }) async {
      await press(tester, '녹음 시작하기');
      mic.input.add(_pcm(seconds, level: level));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
    }

    testWidgets('너무 짧거나 기기가 받지 않을 만큼 작으면 버리고, 조금 작으면 알린다', (tester) async {
      await open(tester);
      await recordStop(tester, 0.5);
      expect(find.text('너무 짧아요. 조금 더 길게 녹음해 주세요.'), findsOneWidget);
      expect(find.text('이 목소리로 저장'), findsNothing);

      // 펌웨어는 가장 큰 소리가 100보다 작으면 받지 않는다
      await recordStop(tester, 2, level: voiceMinPeak - 1);
      expect(find.textContaining('소리가 너무 작아요'), findsOneWidget);
      expect(find.text('이 목소리로 저장'), findsNothing);
      expect(find.bySemanticsLabel('녹음 시작하기'), findsOneWidget);

      await recordStop(tester, 2, level: voiceMinPeak);
      expect(find.textContaining('거의 들리지 않아요'), findsOneWidget);
      await tap(tester, find.text('이 목소리로 저장'));
      expect(repo.saved, hasLength(1));
    });

    testWidgets('다시 녹음한 것이 짧거나 작으면 앞서 녹음한 목소리를 그대로 둔다', (tester) async {
      await open(tester);
      await recordStop(tester, 3);
      expect(find.text('0:03'), findsOneWidget);

      await tap(tester, find.text('다시 녹음하기'));
      mic.input.add(_pcm(0.5));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
      expect(
        find.text('너무 짧아요. 조금 더 길게 녹음해 주세요. 앞서 녹음한 목소리는 그대로 있어요.'),
        findsOneWidget,
      );
      expect(find.text('0:03'), findsOneWidget);

      await tap(tester, find.text('다시 녹음하기'));
      mic.input.add(_pcm(2, level: 10));
      await tester.pumpAndSettle();
      await press(tester, '녹음 멈추기');
      expect(find.textContaining('앞서 녹음한 목소리는 그대로 있어요'), findsOneWidget);
      expect(find.text('0:03'), findsOneWidget);

      await tap(tester, find.text('들어 보기'));
      expect(wavPeak(speaker.played.single), 8000);
      await tap(tester, find.text('그만 듣기'));
      await tap(tester, find.text('이 목소리로 저장'));
      final (_, _, size, duration) = repo.saved.single;
      expect((size, duration), (44 + 96000, const Duration(seconds: 3)));
    });

    testWidgets('녹음 중에 다른 앱으로 가면 거기까지 녹음한다', (tester) async {
      await open(tester);
      await record(tester, 2);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
      expect(mic.stops, 1);
      expect(find.text('이 목소리로 저장'), findsOneWidget);
    });

    Future<void> recorded(WidgetTester tester) async {
      await record(tester, 2);
      await press(tester, '녹음 멈추기');
    }

    testWidgets('저장하지 않은 녹음은 뒤로 가기 전에 묻는다', (tester) async {
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.text('이 목소리로 저장'), findsOneWidget);
      await tap(tester, find.byTooltip('뒤로'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.voice);
      expect(repo.saved, isEmpty);
    });

    testWidgets('설정 탭을 다시 눌러 닫기 전에 묻고, 다른 탭으로 가면 녹음이 남는다', (tester) async {
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('활동'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsNothing);
      await tap(tester, find.text('설정'));
      expect(find.text('이 목소리로 저장'), findsOneWidget);

      await tap(tester, find.text('설정'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(find.text('이 목소리로 저장'), findsOneWidget);
      await tap(tester, find.text('설정'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.settings);
      expect(repo.saved, isEmpty);

      // 나간 화면이 남아서 또 묻지 않는다 (설정 화면의 제목과 하단 탭 가운데 탭)
      await tap(tester, find.text('설정').last);
      expect(find.text('녹음을 지우고 나갈까요?'), findsNothing);
    });

    testWidgets('알림에 가려진 사이 저장이 끝났으면 설정 탭에서 묻지 않고 저장했다고 한다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      await tap(tester, find.text('설정'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsNothing);
      expect(find.byType(AlertDetailScreen), findsNothing);
      expect(find.text('목소리를 저장했어요.'), findsOneWidget);
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('알림 위에서 묻는 동안 저장이 끝나도 나가기가 듣는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      await tap(tester, find.text('설정'));
      expect(find.text('아직 저장하고 있어요'), findsOneWidget);
      repo.saving!.complete();
      await tester.pumpAndSettle();
      await tap(tester, find.text('나가기'));
      expect(find.text('목소리를 저장했어요.'), findsOneWidget);
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('알림 위에서 묻는 동안 저장이 끝나고 머무르면 알림을 닫은 뒤에 나간다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      await tap(tester, find.text('설정'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      await tap(tester, find.text('머무르기'));
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('목소리를 저장했어요.'), findsOneWidget);
      expect(find.byType(AlertDetailScreen), findsNothing);
      expect(find.text('이 목소리로 저장'), findsNothing);
    });

    testWidgets('묻는 창이 누른 알림 때문에 닫히면 그 알림을 닫지 않는다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      await tap(tester, find.text('설정'));
      repo.saving!.complete();
      await tester.pumpAndSettle();
      // 알림을 누르면 창을 닫고 상세를 연다 (app.dart)
      Navigator.of(tester.element(find.text('아직 저장하고 있어요')))
          .popUntil((r) => r is! PopupRoute);
      pushAlertDetail(router, 'a-102');
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('목소리를 저장했어요.'), findsOneWidget);
      expect(find.text('이 목소리로 저장'), findsNothing);
    });

    testWidgets('알림 탭의 "알림 설정"으로 설정을 열 때도 두고 온 녹음을 묻는다', (tester) async {
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('알림'));
      await tap(tester, find.byTooltip('알림 설정'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(locationOf(router), Routes.alerts);
      await tap(tester, find.text('설정'));
      expect(find.text('이 목소리로 저장'), findsOneWidget);
      await tap(tester, find.text('알림'));
      await tap(tester, find.byTooltip('알림 설정'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('홈의 "외출 중이에요"도 두고 온 녹음을 묻고, 묻는 동안 홈이 바뀌어도 나간다', (tester) async {
      var shown = MockHomeRepository.checkingId;
      final router = await open(
        tester,
        location: Routes.voice,
        shownHome: () => shown,
      );
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('홈'));
      await tap(tester, find.text('외출 중이에요'));
      expect(find.text('녹음을 지우고 나갈까요?'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(locationOf(router), Routes.home);

      await tap(tester, find.text('외출 중이에요'));
      shown = MockHomeRepository.normalId;
      ProviderScope.containerOf(tester.element(find.text('나가기')))
          .invalidate(homeStateProvider);
      await tester.pumpAndSettle();
      expect(find.text('외출 중이에요', skipOffstage: false), findsNothing);
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.settingsLife);
      expect(find.text('이 목소리로 저장', skipOffstage: false), findsNothing);
    });

    testWidgets('녹음하지 않았으면 설정 탭으로 묻지 않고 나간다', (tester) async {
      final router = await open(tester, location: Routes.voiceRecord);
      await tap(tester, find.text('설정'));
      expect(locationOf(router), Routes.settings);
    });

    testWidgets('등록 중 저장이 계속 안 되면 건너뛸 수 있다', (tester) async {
      repo.error = Exception('network');
      final router = await open(tester);
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      await tap(tester, find.text('나중에 녹음할게요'));
      await tap(tester, find.text('나가기'));
      expect(locationOf(router), Routes.registerDone);
    });

    testWidgets('묻는 동안 저장이 끝나면 창을 닫은 뒤 한 번만 나간다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester, location: Routes.voice);
      unawaited(router.push(Routes.voiceRecord));
      await tester.pumpAndSettle();
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.text('아직 저장하고 있어요'), findsOneWidget);
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(find.text('아직 저장하고 있어요'), findsOneWidget);
      await tap(tester, find.text('머무르기'));
      expect(locationOf(router), Routes.voice);
    });

    testWidgets('저장하는 동안 연 알림을 닫지 않고, 돌아오면 나간다', (tester) async {
      repo.saving = Completer<void>();
      final router = await open(tester);
      await recorded(tester);
      await tap(tester, find.text('이 목소리로 저장'));
      unawaited(router.push(Routes.alertDetail('a-101')));
      await tester.pumpAndSettle();
      repo.saving!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDetailScreen), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(locationOf(router), Routes.registerDone);
    });

    testWidgets('마이크가 켜지는 사이에 다른 탭으로 가면 녹음하지 않는다', (tester) async {
      await open(tester, location: Routes.voiceRecord);
      mic.opening = Completer<void>();
      await press(tester, '녹음 시작하기');
      await tap(tester, find.text('활동'));
      mic.opening!.complete();
      await tester.pumpAndSettle();
      expect(mic.stops, 1);
      expect(mic.input.hasListener, isFalse);
    });

    testWidgets('녹음하는 사이에 더 급한 집이 생겨도 처음 집에 저장한다', (tester) async {
      var home = _home;
      final c = ProviderContainer(
        overrides: [
          voiceRecorderProvider.overrideWithValue(() => mic),
          voicePlayerProvider.overrideWithValue(() => speaker),
          voiceRepositoryProvider.overrideWithValue(repo),
          registeredHouseholdProvider.overrideWith((ref) async => home),
        ],
      );
      await pumpApp(tester, c, signedIn: true, location: Routes.voiceRecord);
      await recorded(tester);
      home = const RegisteredHousehold(householdId: 'h2', alias: '하계동 F');
      c.invalidate(registeredHouseholdProvider);
      await tester.pumpAndSettle();
      expect(find.textContaining('하계동 E'), findsOneWidget);
      await tap(tester, find.text('이 목소리로 저장'));
      expect(repo.saved.single.$1, 'h1');
    });

    testWidgets('목소리를 받는 사이에 앱을 떠나면 틀지 않는다', (tester) async {
      repo
        ..messages = [VoiceMessage(path: 'h1/b.wav', createdAt: DateTime.now())]
        ..file = Completer<Uint8List>();
      await open(tester, location: Routes.voice);
      await press(tester, '지금 목소리 듣기');
      addTearDown(() {
        for (final s in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(s);
        }
      });
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      repo.file!.complete((VoiceRecording(16000)..add(_pcm(2))).toWav());
      await tester.pump();
      await tester.pump();
      expect(speaker.played, isEmpty);
    });

    testWidgets('전화 등으로 마이크를 잃으면 거기까지 녹음한다', (tester) async {
      await open(tester);
      await record(tester, 2);
      unawaited(mic.input.close());
      await tester.pumpAndSettle();
      expect(find.text('녹음 중'), findsNothing);
      expect(find.text('이 목소리로 저장'), findsOneWidget);
    });

    testWidgets('녹음 중에 다른 탭으로 가면 멈춘다', (tester) async {
      await open(tester, location: Routes.voiceRecord);
      await record(tester, 2);
      await tap(tester, find.text('활동'));
      expect(mic.stops, 1);
    });

    testWidgets('듣다가 녹음 화면으로 가면 소리를 멈추고, 늦게 받은 소리도 틀지 않는다', (tester) async {
      repo.messages = [
        VoiceMessage(path: 'h1/b.wav', createdAt: DateTime.now()),
      ];
      repo.file = Completer<Uint8List>();
      await open(tester, location: Routes.voice);
      await press(tester, '지금 목소리 듣기');
      await tap(tester, find.text('다시 녹음하기'));
      repo.file!.complete((VoiceRecording(16000)..add(_pcm(2))).toWav());
      await tester.pumpAndSettle();
      expect(speaker.played, isEmpty);

      await tap(tester, find.byTooltip('뒤로'));
      await press(tester, '지금 목소리 듣기');
      expect(speaker.isPlaying, isTrue);
      await tap(tester, find.text('다시 녹음하기'));
      expect(speaker.isPlaying, isFalse);
    });

    testWidgets('등록 중에는 건너뛸 수 있고, 설정에서는 가족 음성으로 돌아온다', (tester) async {
      final router = await open(tester);
      await tap(tester, find.text('나중에 녹음할게요'));
      expect(locationOf(router), Routes.registerDone);

      router.go(Routes.voiceRecord);
      await tester.pumpAndSettle();
      expect(find.text('나중에 녹음할게요'), findsNothing);
      await record(tester, 2);
      await press(tester, '녹음 멈추기');
      await tap(tester, find.text('이 목소리로 저장'));
      expect(locationOf(router), Routes.voice);
    });

    testWidgets('가구가 없으면 저장하지 않고 등록하라고 한다', (tester) async {
      await open(tester, home: null);
      await record(tester, 2);
      await press(tester, '녹음 멈추기');
      await tap(tester, find.text('이 목소리로 저장'));
      expect(find.textContaining('기기를 먼저 등록'), findsOneWidget);
      expect(repo.saved, isEmpty);
    });

    testWidgets('읽지 못했어도 1분 뒤 다시 읽는다', (tester) async {
      repo.readError = Exception('offline');
      await open(tester, location: Routes.voice);
      expect(find.text('정보를 불러오지 못했어요.'), findsOneWidget);
      repo.readError = null;
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(find.text('아직 저장한 목소리가 없어요'), findsOneWidget);
    });

    testWidgets('저장한 목소리가 없으면 없다고 하고 녹음을 권한다', (tester) async {
      await open(tester, location: Routes.voice);
      expect(find.text('아직 저장한 목소리가 없어요'), findsOneWidget);
      expect(find.text('녹음하기'), findsOneWidget);
    });

    testWidgets('저장한 목소리를 듣고, 기기에 저장됐다고 하지 않는다', (tester) async {
      repo.messages = [
        VoiceMessage(
          path: 'h1/b.wav',
          createdAt: DateTime.now(),
          duration: const Duration(seconds: 6),
          by: ' ',
        ),
        VoiceMessage(path: 'h1/a.wav', createdAt: DateTime.utc(2026, 12)),
      ];
      repo.error = Exception('offline');
      await open(tester, location: Routes.voice);
      expect(find.textContaining('기기에 저장됨'), findsNothing);
      expect(find.text('지금 목소리'), findsOneWidget);
      expect(find.text('이전 목소리'), findsOneWidget);
      await press(tester, '지금 목소리 듣기');
      expect(find.textContaining('목소리를 불러오지 못했어요'), findsOneWidget);
      repo.error = null;
      await press(tester, '지금 목소리 듣기');
      expect(speaker.played, hasLength(1));
      await press(tester, '그만 듣기');
      expect(find.bySemanticsLabel('지금 목소리 듣기'), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(320, 568)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('넘치지 않는다: ${size.width.toInt()} 글자 $scale배', (
          tester,
        ) async {
          repo.messages = [
            VoiceMessage(
              path: 'h1/b.wav',
              createdAt: DateTime.utc(2026, 11, 28),
              duration: const Duration(seconds: 20),
              by: '보호자1',
            ),
          ];
          final router = await open(tester, textScale: scale);
          tester.view.physicalSize = size;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await press(tester, '녹음 시작하기');
          // 저장은 되지만 "거의 들리지 않아요" 안내가 나오는 크기
          mic.input.add(_pcm(2, level: voiceMinPeak));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await press(tester, '녹음 멈추기');
          expect(tester.takeException(), isNull);
          router.go(Routes.voice);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
