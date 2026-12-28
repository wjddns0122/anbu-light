import 'package:flutter/painting.dart';

/// Figma 변수(shadcn/ui 토큰 + Tailwind 팔레트)를 그대로 옮긴 색.
/// 화면 코드에서는 이 값만 쓴다.
abstract final class AppColors {
  // shadcn/ui 의미 토큰
  static const foreground = Color(0xFF09090B);
  static const mutedForeground = Color(0xFF71717A);
  static const background = Color(0xFFFFFFFF);
  static const card = Color(0xFFFFFFFF);
  static const muted = Color(0xFFF4F4F5);
  static const secondary = Color(0xFFF4F4F5);
  static const border = Color(0xFFE4E4E7);
  static const input = Color(0xFFE4E4E7);
  static const ring = Color(0xFF09090B);
  static const primary = Color(0xFF18181B);
  static const primaryForeground = Color(0xFFFAFAFA);

  // 차트
  static const chart1 = Color(0xFFF97316); // 온도
  static const chart2 = Color(0xFF14B8A6); // 움직임
  static const chart3 = Color(0xFF3B82F6); // 습도
  static const chart4 = Color(0xFFF59E0B); // 지금 시점 강조

  /// 로고 "집 + 빛"의 바탕 (teal 500). 앱 아이콘 바탕과 같다.
  static const brand = Color(0xFF14B8A6);

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);
  static const scrim = Color(0x73000000); // black 45%

  // zinc
  static const zinc50 = Color(0xFFFAFAFA);
  static const zinc100 = Color(0xFFF4F4F5);
  static const zinc200 = Color(0xFFE4E4E7);
  static const zinc300 = Color(0xFFD4D4D8);
  static const zinc400 = Color(0xFFA1A1AA);
  static const zinc500 = Color(0xFF71717A);
  static const zinc700 = Color(0xFF3F3F46);
  static const zinc900 = Color(0xFF18181B);

  // red
  static const red50 = Color(0xFFFEF2F2);
  static const red200 = Color(0xFFFECACA);
  static const red400 = Color(0xFFF87171);
  static const red600 = Color(0xFFDC2626);
  static const red700 = Color(0xFFB91C1C);

  // green
  static const green50 = Color(0xFFF0FDF4);
  static const green100 = Color(0xFFDCFCE7);
  static const green200 = Color(0xFFBBF7D0);
  static const green600 = Color(0xFF16A34A);
  static const green700 = Color(0xFF15803D);

  // amber
  static const amber50 = Color(0xFFFFFBEB);
  static const amber100 = Color(0xFFFEF3C7);
  static const amber200 = Color(0xFFFDE68A);
  static const amber500 = Color(0xFFF59E0B);
  static const amber600 = Color(0xFFD97706);
  static const amber700 = Color(0xFFB45309);
  static const amber800 = Color(0xFF92400E);

  // blue
  static const blue50 = Color(0xFFEFF6FF);
  static const blue200 = Color(0xFFBFDBFE);
  static const blue600 = Color(0xFF2563EB);
  static const blue700 = Color(0xFF1D4ED8);

  // teal
  static const teal50 = Color(0xFFF0FDFA);
  static const teal700 = Color(0xFF0F766E);
}
