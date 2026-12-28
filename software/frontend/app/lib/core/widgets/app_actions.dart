import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_notice.dart';

/// 화면 위쪽(상태 표시줄 아래)에 짧은 안내를 띄운다. 앱의 모든 안내는 이것으로 띄운다.
/// 아래쪽 버튼을 가리지 않고, 4초 뒤 저절로 닫힌다 ([AppNotice]).
/// 위쪽에 급한 버튼이 있으면(글자를 키운 비상 화면의 119) [atBottom]으로 아래에 띄운다.
/// [actionLabel]을 주면 버튼("설정 열기" 같은)을 두고, 누르면 [onAction]을 부른다.
void showAppMessage(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  bool atBottom = false,
}) => AppNotice.show(
  context,
  message,
  actionLabel: actionLabel,
  onAction: onAction,
  atBottom: atBottom,
);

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
