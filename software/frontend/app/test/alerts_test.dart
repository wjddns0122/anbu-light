// F4 알림 처리: 확인함·방문 요청은 알림을 닫지 않고, 닫을 때는 DB 종료 사유를 남긴다.
import 'dart:async';

import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/core/server_read.dart';
import 'package:anbu_guardian/features/alerts/data/mock_alert_repository.dart';
import 'package:anbu_guardian/features/alerts/domain/alert_models.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_detail_screen.dart';
import 'package:anbu_guardian/features/alerts/presentation/alert_providers.dart';
import 'package:anbu_guardian/features/home/data/mock_home_repository.dart';
import 'package:anbu_guardian/features/home/presentation/home_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// 처리 요청을 기록하는 mock
class _RecordingAlertRepository extends MockAlertRepository {
  final calls = <String>[];
  final closed = <(String, CloseReason)>[];

  @override
  Future<void> acknowledge(String alertId) {
    calls.add('acknowledge $alertId');
    return super.acknowledge(alertId);
  }

  @override
  Future<void> requestVisit(String alertId) {
    calls.add('requestVisit $alertId');
    return super.requestVisit(alertId);
  }

  @override
  Future<void> close(String alertId, CloseReason reason) async {
    closed.add((alertId, reason));
  }
}

/// 닫기 요청이 실패하는 mock
class _FailingCloseRepository extends MockAlertRepository {
  @override
  Future<void> close(String alertId, CloseReason reason) async =>
      throw Exception('offline');
}

/// 확인 요청이 실패하는 mock
class _FailingAcknowledgeRepository extends MockAlertRepository {
  @override
  Future<void> acknowledge(String alertId) async => throw Exception('offline');
}

/// 확인 요청이 끝나지 않고 기다리는 mock
class _SlowAcknowledgeRepository extends _RecordingAlertRepository {
  final ack = Completer<void>();

  @override
  Future<void> acknowledge(String alertId) => ack.future;
}

const _a102 = MockAlertRepository.noResponseId;

void main() {
  test('종료 사유와 처리 단계가 DB(alerts.close_reason, state) 값과 같다', () {
    // software/backend/supabase/migrations/20261202090148_backend_schema.sql
    expect(CloseReason.values.map((r) => r.dbValue), [
      'normal',
      'outing',
      'hospital',
      'ems',
      'device_issue',
      'false_alarm',
    ]);
    expect(AlertState.values.map((s) => s.dbValue), [
      'open',
      'acknowledged',
      'visit_requested',
      'closed',
    ]);
  });

  late _RecordingAlertRepository repo;
  late ProviderContainer container;
  setUp(() {
    repo = _RecordingAlertRepository();
    container = ProviderContainer(
      overrides: [alertRepositoryProvider.overrideWithValue(repo)],
    );
  });

  testWidgets('"확인했어요"는 알림을 닫지 않고 확인함으로 남긴다', (tester) async {
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('확인했어요'));

    expect(repo.calls, ['acknowledge $_a102']);
    expect(repo.closed, isEmpty);
    expect(locationOf(router), Routes.alertDetail(_a102));
    expect(find.text('확인함'), findsOneWidget);
  });

  testWidgets('B9 홈 · 비상에서 바로 119·어르신께 전화·확인했어요를 누른다', (tester) async {
    await pumpApp(tester, container, signedIn: true);
    container
        .read(selectedHouseholdProvider.notifier)
        .select(MockHomeRepository.emergencyId);
    await goTo(tester, container, Routes.home);
    expect(find.text('119에 전화하기'), findsOneWidget);
    expect(find.text('어르신께 전화'), findsOneWidget);
    await tap(tester, find.text('확인했어요'));
    expect(repo.calls, ['acknowledge ${MockAlertRepository.emergencyId}']);
    expect(repo.closed, isEmpty);
  });

  testWidgets('B9 확인 요청이 실패하면 알리고 다시 누를 수 있다', (tester) async {
    final c = ProviderContainer(
      overrides: [
        alertRepositoryProvider.overrideWithValue(
          _FailingAcknowledgeRepository(),
        ),
      ],
    );
    await pumpApp(tester, c, signedIn: true);
    c
        .read(selectedHouseholdProvider.notifier)
        .select(MockHomeRepository.emergencyId);
    await goTo(tester, c, Routes.home);
    await tap(tester, find.text('확인했어요'));
    expect(find.text('처리하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.'), findsOneWidget);
    expect(find.text('확인했어요'), findsOneWidget);
    expect(find.text('확인함'), findsNothing);
  });

  testWidgets('홈 · 알림은 이미 확인한 알림이면 확인 버튼 없이 상세로 보낸다', (tester) async {
    final router = await pumpApp(tester, container, signedIn: true);
    container
        .read(selectedHouseholdProvider.notifier)
        .select(MockHomeRepository.alertId);
    await goTo(tester, container, Routes.home);
    expect(find.text('119에 전화하기'), findsNothing);
    expect(find.text('확인했어요'), findsNothing);
    await tap(tester, find.text('알림 열고 처리하기'));
    expect(locationOf(router), Routes.alertDetail(_a102));
  });

  testWidgets('방문 요청은 알림을 닫지 않는다', (tester) async {
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('기관 담당자에게 방문 요청'));

    expect(repo.calls, ['requestVisit $_a102']);
    expect(repo.closed, isEmpty);
    expect(locationOf(router), Routes.alertDetail(_a102));
    expect(find.text('기관에 방문을 요청했어요'), findsOneWidget);
    // 방문을 요청했으면 확인한 것으로 본다
    expect(find.text('확인함'), findsOneWidget);
  });

  testWidgets('B5에서 답을 골라 닫으면 그 사유로 닫고 B8로 간다', (tester) async {
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('외출·병원 등 답 고르고 알림 닫기'));
    await tap(tester, find.text('잘못 울린 알림이에요'));
    await tap(tester, find.text('이 답으로 알림 닫기'));

    expect(repo.closed, [(_a102, CloseReason.falseAlarm)]);
    expect(locationOf(router), Routes.alertClosed(_a102));
  });

  testWidgets('확인 요청 중에 닫기를 고르면 확인이 끝난 뒤 닫는다', (tester) async {
    final slow = _SlowAcknowledgeRepository();
    final router = await pumpApp(
      tester,
      ProviderContainer(
        overrides: [alertRepositoryProvider.overrideWithValue(slow)],
      ),
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('확인했어요'));
    await tap(tester, find.text('외출·병원 등 답 고르고 알림 닫기'));
    await tap(tester, find.text('잘못 울린 알림이에요'));
    await tap(tester, find.text('이 답으로 알림 닫기'));

    expect(slow.closed, isEmpty);
    expect(locationOf(router), Routes.alertDetail(_a102));
    slow.ack.complete();
    await tester.pumpAndSettle();
    expect(slow.closed, [(_a102, CloseReason.falseAlarm)]);
    expect(locationOf(router), Routes.alertClosed(_a102));
  });

  testWidgets('서버가 대답하지 않으면 알리고 다시 누를 수 있다', (tester) async {
    final slow = _SlowAcknowledgeRepository();
    final router = await pumpApp(
      tester,
      ProviderContainer(
        overrides: [alertRepositoryProvider.overrideWithValue(slow)],
      ),
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('확인했어요')); // 대답이 오지 않는다
    await tester.pump(serverTimeout + const Duration(seconds: 1));
    await tester.pump();
    expect(find.textContaining('인터넷 연결을 확인'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));

    await tap(tester, find.text('외출·병원 등 답 고르고 알림 닫기'));
    await tap(tester, find.text('잘못 울린 알림이에요'));
    await tap(tester, find.text('이 답으로 알림 닫기'));
    expect(slow.closed, [(_a102, CloseReason.falseAlarm)]);
    expect(locationOf(router), Routes.alertClosed(_a102));
  });

  testWidgets('C1 "답 고르고 닫기"가 알림을 닫고 B8로 간다', (tester) async {
    final router = await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alerts,
    );
    await tap(tester, find.text('답 고르고 닫기'));
    await tap(tester, find.text('외출 중이었어요'));
    await tap(tester, find.text('이 답으로 알림 닫기'));

    expect(repo.closed, [(_a102, CloseReason.outing)]);
    expect(locationOf(router), Routes.alertClosed(_a102));
  });

  testWidgets('C1 "답 고르고 닫기"가 실패하면 알리고 목록에 남는다', (tester) async {
    final router = await pumpApp(
      tester,
      ProviderContainer(
        overrides: [
          alertRepositoryProvider.overrideWithValue(_FailingCloseRepository()),
        ],
      ),
      signedIn: true,
      location: Routes.alerts,
    );
    await tap(tester, find.text('답 고르고 닫기'));
    await tap(tester, find.text('외출 중이었어요'));
    await tap(tester, find.text('이 답으로 알림 닫기'));

    expect(find.textContaining('처리하지 못했어요'), findsOneWidget);
    expect(locationOf(router), Routes.alerts);
  });

  testWidgets('답 고르기에는 알림을 닫지 않는 "방문 요청"이 없다', (tester) async {
    await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(_a102),
    );
    await tap(tester, find.text('외출·병원 등 답 고르고 알림 닫기'));
    expect(find.text('방문을 부탁할게요'), findsNothing);
    expect(find.text('119로 병원에 가셨어요'), findsOneWidget);
  });

  testWidgets('C1 거르기 탭이 목록을 거른다', (tester) async {
    await pumpApp(tester, container, signedIn: true, location: Routes.alerts);
    expect(find.text('중계동 B'), findsOneWidget);
    expect(find.text('온도 낮음 → 정상'), findsNothing);

    await tap(tester, find.text('지난 알림').first);
    expect(find.text('중계동 B'), findsNothing);
    expect(find.text('온도 낮음 → 정상'), findsOneWidget);

    await tap(tester, find.text('전체'));
    expect(find.text('중계동 B'), findsOneWidget);
    expect(find.text('온도 낮음 → 정상'), findsOneWidget);
  });

  testWidgets('B6 비상 상세는 "비상" 배지를 보인다', (tester) async {
    await pumpApp(
      tester,
      container,
      signedIn: true,
      location: Routes.alertDetail(MockAlertRepository.emergencyId),
    );
    expect(find.byType(AlertDetailScreen), findsOneWidget);
    expect(find.text('비상'), findsOneWidget);
  });
}
