/// A0 글자 크기 (F13). 휴대폰에서 정한 글자 크기에 [factor]를 곱한다.
/// 보호자·담당자가 40~50대라 처음 켤 때 한 번 고르게 한다.
enum TextSize {
  normal('보통', '기본 크기', 1.0),
  large('크게', '추천 · 조금 더 크게', 1.15),
  extraLarge('아주 크게', '가장 크게', 1.3);

  const TextSize(this.label, this.detail, this.factor);

  final String label;
  final String detail;
  final double factor;

  /// 저장한 이름(`name`)으로 찾는다. 모르는 값이면 null.
  static TextSize? fromName(String? name) {
    for (final size in values) {
      if (size.name == name) return size;
    }
    return null;
  }
}

/// 고른 글자 크기를 이 폰에 둔다.
abstract interface class TextSizeStore {
  /// 아직 고르지 않았으면 null
  Future<TextSize?> read();

  Future<void> write(TextSize size);
}
