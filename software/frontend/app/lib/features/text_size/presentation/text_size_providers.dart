import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/text_size_stores.dart';
import '../domain/text_size.dart';

/// `main.dart`가 폰에 저장하는 구현으로 바꾼다.
final textSizeStoreProvider = Provider<TextSizeStore>(
  (ref) => MemoryTextSizeStore(),
);

/// 앱을 켤 때 읽어 둔 값 (`main.dart`). null이면 처음이라 A0를 먼저 보인다.
/// 개발용 실행과 시험은 이미 "보통"을 고른 것으로 친다 (A0를 건너뛴다).
final savedTextSizeProvider = Provider<TextSize?>((ref) => TextSize.normal);

/// 지금 고른 글자 크기. null이면 아직 고르지 않았다.
final textSizeProvider = NotifierProvider<TextSizeController, TextSize?>(
  TextSizeController.new,
);

class TextSizeController extends Notifier<TextSize?> {
  @override
  TextSize? build() => ref.read(savedTextSizeProvider);

  /// 바로 앱 전체에 적용하고 폰에 저장한다. 저장하지 못해도 이번에는 고른 크기로 보인다.
  Future<void> choose(TextSize size) async {
    state = size;
    await ref.read(textSizeStoreProvider).write(size);
  }
}
