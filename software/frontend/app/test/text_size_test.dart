// A0 글자 크기(F13): 처음 켤 때 한 번 고르고, 휴대폰 글자 크기에 곱해 앱 전체에 적용한다.
import 'package:anbu_guardian/core/router/routes.dart';
import 'package:anbu_guardian/features/auth/presentation/login_email_screen.dart';
import 'package:anbu_guardian/features/home/presentation/home_screen.dart';
import 'package:anbu_guardian/features/text_size/data/text_size_stores.dart';
import 'package:anbu_guardian/features/text_size/domain/text_size.dart';
import 'package:anbu_guardian/features/text_size/presentation/text_size_providers.dart';
import 'package:anbu_guardian/features/text_size/presentation/text_size_scope.dart';
import 'package:anbu_guardian/features/text_size/presentation/text_size_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// [saved]는 앱을 켤 때 이 폰에 저장돼 있던 값 (null이면 처음 켬)
ProviderContainer _container(MemoryTextSizeStore store, {TextSize? saved}) =>
    ProviderContainer(
      overrides: [
        textSizeStoreProvider.overrideWithValue(store),
        savedTextSizeProvider.overrideWithValue(saved),
      ],
    );

/// [finder] 자리의 글자 배율
double _scaleAt(WidgetTester tester, Finder finder) =>
    MediaQuery.textScalerOf(tester.element(finder)).scale(10) / 10;

void main() {
  testWidgets('처음 켜면 로그인 전에 글자 크기를 묻고, 고른 크기로 시작한다', (tester) async {
    final store = MemoryTextSizeStore();
    final router = await pumpApp(tester, _container(store));
    expect(find.byType(TextSizeScreen), findsOneWidget);
    expect(find.text('글자 크기를 골라 주세요'), findsOneWidget);
    // 추천인 "크게"가 골라져 있다
    expect(find.text('미리 보기 · 크게'), findsOneWidget);

    await tap(tester, find.text('아주 크게'));
    expect(find.text('미리 보기 · 아주 크게'), findsOneWidget);
    // 고르는 동안은 미리 보기만 커진다
    expect(_scaleAt(tester, find.text('10:03에 움직임이 있었어요')), 1.3);
    expect(_scaleAt(tester, find.text('글자 크기를 골라 주세요')), 1);
    expect(store.size, isNull);

    await tap(tester, find.text('이 크기로 시작하기'));
    expect(locationOf(router), Routes.login);
    expect(store.size, TextSize.extraLarge);
    expect(_scaleAt(tester, find.byType(LoginEmailScreen)), 1.3);
  });

  testWidgets('휴대폰 글자가 이미 가장 크면 더 커지지 않는다고 알린다', (tester) async {
    await pumpApp(tester, _container(MemoryTextSizeStore()), textScale: 2);
    expect(find.textContaining('더 커지지 않아요'), findsOneWidget);
    expect(find.textContaining('모든 글자가 바뀌어요'), findsNothing);
  });

  testWidgets('두 크기가 2배에서 멈춰 같아지면 같다고 알린다', (tester) async {
    await pumpApp(tester, _container(MemoryTextSizeStore()), textScale: 1.8);
    expect(find.textContaining('"크게"와 "아주 크게"가 같아요'), findsOneWidget);
  });

  testWidgets('로그인해 있는 폰이면 고른 뒤 홈으로 간다', (tester) async {
    final store = MemoryTextSizeStore();
    final container = _container(store);
    final router = await pumpApp(tester, container, signedIn: true);
    expect(find.byType(TextSizeScreen), findsOneWidget);
    await tap(tester, find.text('보통'));
    await tap(tester, find.text('이 크기로 시작하기'));
    expect(locationOf(router), Routes.home);
    expect(store.size, TextSize.normal);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('이미 골랐으면 묻지 않고 그 크기로 연다', (tester) async {
    final store = MemoryTextSizeStore();
    await pumpApp(tester, _container(store, saved: TextSize.large));
    expect(find.byType(TextSizeScreen), findsNothing);
    expect(find.byType(LoginEmailScreen), findsOneWidget);
    expect(_scaleAt(tester, find.byType(LoginEmailScreen)), 1.15);
  });

  testWidgets('휴대폰 글자 크기에 곱하고, 2배를 넘지 않는다', (tester) async {
    for (final (system, size, expected) in [
      (1.0, TextSize.normal, 1.0),
      (1.5, TextSize.large, 1.725),
      (1.5, TextSize.extraLarge, 1.95),
      (2.0, TextSize.extraLarge, 2.0),
      // 휴대폰에서 이미 2배보다 크게 정했으면 줄이지 않는다
      (2.5, TextSize.extraLarge, 2.5),
      (2.5, TextSize.normal, 2.5),
    ]) {
      await tester.pumpWidget(const SizedBox());
      await pumpApp(
        tester,
        _container(MemoryTextSizeStore(), saved: size),
        textScale: system,
      );
      expect(
        _scaleAt(tester, find.byType(LoginEmailScreen)),
        closeTo(expected, 0.001),
        reason: '$system × ${size.factor}',
      );
    }
  });

  testWidgets('설정 → 글자 크기에서 바꾸면 저장하고 설정으로 돌아온다 (C5)', (tester) async {
    final store = MemoryTextSizeStore()..size = TextSize.large;
    final router = await pumpApp(
      tester,
      _container(store, saved: TextSize.large),
      signedIn: true,
      location: Routes.settings,
    );
    // 기타 카드 맨 위 줄에 지금 크기를 보인다
    expect(find.text('크게'), findsOneWidget);
    await tap(tester, find.text('글자 크기'));
    expect(find.byType(TextSizeScreen), findsOneWidget);
    expect(find.text('미리 보기 · 크게'), findsOneWidget);
    expect(find.text('글자 크기를 골라 주세요'), findsNothing);

    await tap(tester, find.text('아주 크게'));
    await tap(tester, find.text('이 크기로 저장'));
    expect(locationOf(router), Routes.settings);
    expect(find.byType(TextSizeScreen), findsNothing);
    expect(store.size, TextSize.extraLarge);
    expect(find.text('아주 크게'), findsOneWidget);
    expect(_scaleAt(tester, find.text('글자 크기')), 1.3);

    // 저장하지 않고 뒤로 가면 그대로 둔다.
    // "글자 크기를 바꿨어요" 안내가 위쪽의 뒤로 가기를 가리므로 사용자가 기다린 것처럼 닫는다.
    await tap(tester, find.text('글자 크기'));
    await tap(tester, find.text('보통'));
    await closeMessage(tester);
    await tap(tester, find.byTooltip('뒤로'));
    expect(store.size, TextSize.extraLarge);
    expect(find.text('아주 크게'), findsOneWidget);
  });

  test('저장한 이름으로 찾고, 모르는 값은 고르지 않은 것으로 본다', () {
    for (final size in TextSize.values) {
      expect(TextSize.fromName(size.name), size);
    }
    expect(TextSize.fromName(null), isNull);
    expect(TextSize.fromName('huge'), isNull);
  });

  test('배율 계산은 휴대폰 배율을 본문 크기에서 잰다', () {
    expect(
      TextSizeScope.scalerFor(const TextScaler.linear(1.2), TextSize.large),
      const TextScaler.linear(1.2 * 1.15),
    );
    const system = TextScaler.linear(1.7);
    expect(TextSizeScope.scalerFor(system, TextSize.normal), same(system));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('A0가 글자 $scale배에서 넘치지 않는다', (tester) async {
      await pumpApp(
        tester,
        _container(MemoryTextSizeStore()),
        textScale: scale,
      );
      for (final size in TextSize.values) {
        await tap(tester, find.text(size.label).last);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
