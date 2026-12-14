import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// 화면 아래에 짧은 안내를 띄운다.
void showAppMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppText.body15.withColor(AppColors.white),
        ),
      ),
    );
}

/// 아직 서버·기기와 연결하지 않은 버튼. 눌러도 조용히 지나가지 않게 알려 준다.
/// 연결할 곳은 `notReady(`로 찾는다.
void notReady(BuildContext context) =>
    showAppMessage(context, '아직 준비 중인 기능이에요.');

/// 전화 앱을 연다. 열지 못하면 번호를 알려 준다.
Future<void> callNumber(BuildContext context, String number) async {
  bool opened;
  try {
    opened = await launchUrl(Uri(scheme: 'tel', path: number));
  } catch (_) {
    opened = false;
  }
  if (!opened && context.mounted) {
    showAppMessage(context, '전화 앱을 열지 못했어요. $number에 직접 전화해 주세요.');
  }
}

/// 119 전화 (F7)
Future<void> call119(BuildContext context) => callNumber(context, '119');
