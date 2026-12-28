import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/text_size.dart';
import 'text_size_providers.dart';

/// 고른 글자 크기(F13, A0)를 앱 전체에 적용한다. `MaterialApp.builder`에 둔다.
/// 휴대폰의 글자 크기에 곱하고, 화면이 넘치지 않게 [maxScale]에서 멈춘다.
class TextSizeScope extends ConsumerWidget {
  const TextSizeScope({super.key, required this.child});

  final Widget child;

  /// 이 배율까지는 화면이 넘치지 않는지 시험한다 (`test/large_text_test.dart`).
  /// 휴대폰에서 이미 더 크게 정했으면 그 크기는 줄이지 않는다.
  static const maxScale = 2.0;

  /// 휴대폰의 배율을 이 글자 크기(본문 16)에서 잰다 (Android 14는 크기마다 배율이 다르다).
  static const _reference = 16.0;

  /// 휴대폰 글자 크기 [system]에 [size]를 곱한 것
  static TextScaler scalerFor(TextScaler system, TextSize size) {
    if (size.factor == 1) return system;
    final base = system.scale(_reference) / _reference;
    return TextScaler.linear(
      math.min(base * size.factor, math.max(maxScale, base)),
    );
  }

  /// [size]를 고르면 보일 글자 크기. A0 미리 보기가 쓴다.
  static TextScaler previewOf(BuildContext context, TextSize size) {
    final system =
        context
            .dependOnInheritedWidgetOfExactType<_SystemTextScale>()
            ?.scaler ??
        MediaQuery.textScalerOf(context);
    return scalerFor(system, size);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    final size = ref.watch(textSizeProvider) ?? TextSize.normal;
    return _SystemTextScale(
      scaler: media.textScaler,
      child: MediaQuery(
        data: media.copyWith(textScaler: scalerFor(media.textScaler, size)),
        child: child,
      ),
    );
  }
}

/// 곱하기 전 휴대폰의 글자 크기
class _SystemTextScale extends InheritedWidget {
  const _SystemTextScale({required this.scaler, required super.child});

  final TextScaler scaler;

  @override
  bool updateShouldNotify(_SystemTextScale old) => scaler != old.scaler;
}
