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

  /// 범례 네모·파형 막대처럼 아주 작은 것
  static const double tiny = 3;
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 10;
  static const double xl = 12;
  static const double xxl = 16;
  static const double sheet = 20;
  static const double pill = 999;

  /// A4 QR 화면의 기기 바닥
  static const double device = 18;
}

/// 자주 쓰는 고정 크기 (버튼 높이, 아이콘 원 등)
abstract final class AppSize {
  /// 손가락으로 누르는 곳의 최소 크기 (Android 접근성 기준 48dp)
  static const double minTap = 48;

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

  /// 둥근 아이콘 바탕(IconCircle) 지름
  static const double circle22 = 22;
  static const double circle28 = 28;
  static const double circle30 = 30;
  static const double circle32 = 32;
  static const double circle36 = 36;
  static const double circle52 = 52;
  static const double circle60 = 60;

  /// 와이파이 줄 아이콘 칸
  static const double iconBox = 26;

  /// A1 로고 상자와 그 안의 로고, A0 아이콘 상자
  static const double logo = 52;
  static const double logoSymbol = 36;

  /// A0 글자 견본 칸
  static const double textSample = 40;

  /// A2 코드 칸·숫자 키패드
  static const double codeCell = 56;
  static const double keypadKey = 48;
  static const double caretWidth = 2;
  static const double caretHeight = 24;

  /// 바텀시트 손잡이 폭
  static const double sheetHandle = 40;

  /// 줄 오른쪽 끝 시각의 최대 폭 (넘으면 줄을 바꾼다)
  static const double trailingTime = 130;

  /// 위쪽 안내(AppNotice)의 최대 폭 (넓은 화면에서 한 줄이 너무 길어지지 않게)
  static const double noticeMaxWidth = 560;

  /// A7 녹음 멈춤 버튼과 안쪽 네모
  static const double recordButton = 80;
  static const double recordStop = 26;

  /// A4 QR 화면 (뷰파인더, 기기 바닥, QR 라벨, 스캔 선)
  static const double qrFrame = 188;
  static const double qrDevice = 140;
  static const double qrLabel = 70;
  static const double scanLine = 2;
}

/// 차트 크기 (Figma 차트 높이·원형 지름)
abstract final class AppChart {
  static const double ring64 = 64;
  static const double ring72 = 72;
  static const double ring76 = 76;
  static const double ring88 = 88;

  static const double h22 = 22;
  static const double h26 = 26;
  static const double h36 = 36;
  static const double h40 = 40;
  static const double h56 = 56;
  static const double h64 = 64;
  static const double h70 = 70;
  static const double h80 = 80;
  static const double h96 = 96;

  /// C1 30일 막대 폭
  static const double barThin = 7;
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
  static const double compact = 15;
  static const double scan = 56;
}
