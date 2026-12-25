import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../widgets/app_actions.dart';

/// 휴대폰 설정 화면을 연다. 받는 쪽은 `MainActivity.kt`.
const systemSettingsChannel = MethodChannel('kr.anbulight/system_settings');

Future<void> openWifiSettings(BuildContext context) =>
    _open(context, 'wifi', '휴대폰 설정에서 와이파이를 직접 열어 주세요.');

/// 이 앱의 권한을 켜는 화면
Future<void> openAppSettings(BuildContext context) =>
    _open(context, 'app', '휴대폰 설정에서 안부등 앱을 직접 열어 주세요.');

Future<void> _open(BuildContext context, String page, String fallback) async {
  try {
    await systemSettingsChannel.invokeMethod<void>(page);
  } on PlatformException {
    if (context.mounted) showAppMessage(context, fallback);
  } on MissingPluginException {
    if (context.mounted) showAppMessage(context, fallback);
  }
}
