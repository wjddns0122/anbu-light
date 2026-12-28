// 짧은 안내(showAppMessage)는 화면 위쪽에 뜬다. 119 띠를 위급할 때만 두면서
// 화면 맨 아래가 주 버튼 자리가 되었으므로, 안내가 그 버튼을 가리면 안 된다.
import 'package:anbu_guardian/core/theme/app_theme.dart';
import 'package:anbu_guardian/core/widgets/app_actions.dart';
import 'package:anbu_guardian/core/widgets/app_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _long = '녹음을 시작하지 못했어요. 마이크를 쓰는 다른 앱을 닫고 다시 눌러 주세요.';

/// 앱의 단계 화면처럼 본문 맨 아래에 주 버튼이 있는 화면을 띄운다 (SnackBar라면 가려지는 자리).
/// 버튼을 누른 횟수를 돌려준다.
Future<List<int>> _pump(
  WidgetTester tester, {
  Size size = const Size(360, 800),
  double textScale = 1,
  double statusBar = 0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(top: statusBar);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final presses = <int>[0];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        appBar: AppBar(title: const Text('화면')),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: () => presses[0]++,
                  child: const Text('주 버튼'),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return presses;
}

/// 지금 화면의 context로 안내를 띄우고 다 내려올 때까지 기다린다.
Future<void> _show(
  WidgetTester tester,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) async {
  showAppMessage(
    tester.element(find.byType(Scaffold)),
    message,
    actionLabel: actionLabel,
    onAction: onAction,
  );
  await tester.pumpAndSettle();
}

/// 안내 카드(둥근 검은 바탕)의 자리. 안쪽 버튼의 Material보다 먼저 찾힌다.
Rect _card(WidgetTester tester) => tester.getRect(
  find
      .descendant(of: find.byType(AppNotice), matching: find.byType(Material))
      .first,
);

void main() {
  testWidgets('상태 표시줄 바로 아래, 화면 위쪽에 뜬다', (tester) async {
    await _pump(tester, statusBar: 24);
    await _show(tester, '저장했어요.');
    expect(find.text('저장했어요.'), findsOneWidget);
    final card = _card(tester);
    expect(card.top, greaterThanOrEqualTo(24));
    expect(card.bottom, lessThan(800 / 4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('떠 있는 동안에도 맨 아래 버튼을 누를 수 있다', (tester) async {
    final presses = await _pump(tester);
    await _show(tester, _long);
    // 가려 있으면 flutter_test_config.dart 설정으로 tap이 실패한다
    await tester.tap(find.text('주 버튼'));
    await tester.pump();
    expect(presses.single, 1);
    expect(find.text(_long), findsOneWidget);
    expect(
      _card(tester).bottom,
      lessThan(tester.getRect(find.byType(FilledButton)).top),
    );
  });

  testWidgets('새 안내가 오면 앞의 것을 바로 바꾼다', (tester) async {
    await _pump(tester);
    await _show(tester, '첫 안내');
    showAppMessage(tester.element(find.byType(Scaffold)), '둘째 안내');
    await tester.pump();
    expect(find.text('첫 안내'), findsNothing);
    expect(find.text('둘째 안내'), findsOneWidget);
    expect(find.byType(AppNotice), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('둘째 안내'), findsOneWidget);
  });

  testWidgets('버튼을 누르면 닫고 할 일을 부른다', (tester) async {
    await _pump(tester);
    var opened = 0;
    await _show(
      tester,
      '마이크 권한을 켜야 녹음할 수 있어요.',
      actionLabel: '설정 열기',
      onAction: () => opened++,
    );
    await tester.tap(find.text('설정 열기'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('설정 열기')); // 닫히는 동안 한 번 더
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(AppNotice), findsNothing);
  });

  testWidgets('4초 뒤 저절로 닫힌다', (tester) async {
    await _pump(tester);
    await _show(tester, '저장했어요.');
    await tester.pump(AppNotice.duration - const Duration(milliseconds: 100));
    expect(find.text('저장했어요.'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.byType(AppNotice), findsNothing);
  });

  testWidgets('누르거나 위로 밀면 닫힌다', (tester) async {
    await _pump(tester);
    await _show(tester, '누르면 닫혀요');
    await tester.tap(find.text('누르면 닫혀요'));
    await tester.pumpAndSettle();
    expect(find.byType(AppNotice), findsNothing);

    await _show(tester, '밀면 닫혀요');
    await tester.fling(find.text('밀면 닫혀요'), const Offset(0, -200), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(AppNotice), findsNothing);
  });

  testWidgets('화면을 옮겨도 남는다 (저장하고 나가는 화면)', (tester) async {
    await _pump(tester);
    await _show(tester, '목소리를 저장했어요.');
    Navigator.of(tester.element(find.byType(Scaffold))).push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('다음'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('다음'), findsOneWidget);
    expect(find.text('목소리를 저장했어요.'), findsOneWidget);
    expect(_card(tester).top, lessThan(800 / 4));
  });

  testWidgets('화면 읽기가 뜰 때 읽어 준다 (liveRegion)', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    await _show(tester, '저장했어요.');
    expect(
      tester.getSemantics(find.text('저장했어요.')),
      isSemantics(label: '저장했어요.', isLiveRegion: true, hasDismissAction: true),
    );
    semantics.dispose();
  });

  for (final width in [320.0, 360.0]) {
    testWidgets('글자 2배여도 넘치지 않고 버튼까지 보인다: $width', (tester) async {
      final presses = await _pump(
        tester,
        size: Size(width, 800),
        textScale: 2,
        statusBar: 24,
      );
      var opened = 0;
      await _show(
        tester,
        _long,
        actionLabel: '설정 열기',
        onAction: () => opened++,
      );
      expect(tester.takeException(), isNull);
      final card = _card(tester);
      expect(card.left, greaterThanOrEqualTo(0));
      expect(card.right, lessThanOrEqualTo(width));
      expect(card.top, greaterThanOrEqualTo(24));
      // 여러 줄로 늘어나도 맨 아래 버튼까지는 내려오지 않는다
      expect(
        card.bottom,
        lessThan(tester.getRect(find.byType(FilledButton)).top),
      );
      await tester.tap(find.text('주 버튼'));
      await tester.pump();
      await tester.tap(find.text('설정 열기'));
      await tester.pumpAndSettle();
      expect((presses.single, opened), (1, 1));
    });
  }
}
