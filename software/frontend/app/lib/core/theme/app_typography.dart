import 'package:flutter/painting.dart';

import 'app_colors.dart';

/// Figma 글자 크기(9~64)를 이름으로 묶은 것. 굵기와 색은 확장으로 바꾼다.
/// 예: `AppText.body14.semibold.withColor(AppColors.mutedForeground)`
abstract final class AppText {
  static const fontFamily = 'Pretendard';

  static TextStyle _s(double size, FontWeight weight) => TextStyle(
        fontFamily: fontFamily,
        fontSize: size,
        fontWeight: weight,
        height: 1.3,
        letterSpacing: 0,
        color: AppColors.foreground,
      );

  static final display64 = _s(64, FontWeight.w600);
  static final timer40 = _s(40, FontWeight.w700);
  static final title30 = _s(30, FontWeight.w700);
  static final title24 = _s(24, FontWeight.w700);
  static final title22 = _s(22, FontWeight.w700);
  static final title20 = _s(20, FontWeight.w700);
  static final title18 = _s(18, FontWeight.w700);
  static final title17 = _s(17, FontWeight.w700);
  static final body16 = _s(16, FontWeight.w400);
  static final body15 = _s(15, FontWeight.w400);
  static final body14 = _s(14, FontWeight.w400);
  static final body13 = _s(13, FontWeight.w400);
  static final caption12 = _s(12, FontWeight.w400);
  static final caption11 = _s(11, FontWeight.w400);
  static final micro10 = _s(10, FontWeight.w400);
  static final micro9 = _s(9, FontWeight.w400);
}

extension AppTextStyleX on TextStyle {
  TextStyle get regular => copyWith(fontWeight: FontWeight.w400);
  TextStyle get medium => copyWith(fontWeight: FontWeight.w500);
  TextStyle get semibold => copyWith(fontWeight: FontWeight.w600);
  TextStyle get bold => copyWith(fontWeight: FontWeight.w700);
  TextStyle get muted => copyWith(color: AppColors.mutedForeground);
  TextStyle withColor(Color color) => copyWith(color: color);

  /// 여러 줄 문단용 줄 간격 (Figma 13/19, 15/22 ≈ 1.45)
  TextStyle get paragraph => copyWith(height: 1.45);
}
