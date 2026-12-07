import 'package:flutter/widgets.dart';

/// Figma auto layout 간격·안쪽 여백 값.
abstract final class AppSpace {
  static const double s1 = 1;
  static const double s2 = 2;
  static const double s3 = 3;
  static const double s4 = 4;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s10 = 10;
  static const double s12 = 12;
  static const double s14 = 14;
  static const double s16 = 16;
  static const double s18 = 18;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s28 = 28;
  static const double s36 = 36;

  /// 화면 좌우 여백 (탭 화면 16, 단계 화면 20, 로그인 24)
  static const screenTab = EdgeInsets.fromLTRB(16, 4, 16, 12);
  static const screenFlow = EdgeInsets.fromLTRB(20, 16, 20, 16);
  static const screenLogin = EdgeInsets.fromLTRB(24, 12, 24, 16);
}

abstract final class AppRadius {
  static const double xs = 2;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 10;
  static const double xl = 12;
  static const double xxl = 16;
  static const double sheet = 20;
  static const double pill = 999;

  static BorderRadius circular(double r) => BorderRadius.circular(r);
}

/// 자주 쓰는 고정 크기 (버튼 높이, 아이콘 원 등)
abstract final class AppSize {
  static const double buttonXl = 60;
  static const double buttonLg = 52;
  static const double buttonMd = 48;
  static const double buttonSm = 44;
  static const double buttonXs = 34;
  static const double buttonXxs = 32;
  static const double buttonTiny = 28;
  static const double input = 48;
  static const double topBar = 52;
  static const double stepBar = 4;
  static const double avatar = 40;
}

abstract final class AppIconSize {
  static const double xxs = 11;
  static const double xs = 12;
  static const double sm = 14;
  static const double md = 16;
  static const double lg = 18;
  static const double xl = 20;
  static const double xxl = 22;
  static const double hero = 26;
  static const double huge = 30;
  static const double jumbo = 36;
}
