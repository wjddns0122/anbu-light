import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 받는 쪽은 `MainActivity.kt`.
const appInfoChannel = MethodChannel('kr.anbulight/app_info');

/// 깔린 앱의 버전과 빌드한 커밋 (예: `0.1.0-3c39801`, `android/app/build.gradle.kts`).
/// 휴대폰이 아니거나 읽지 못하면 null.
final appVersionProvider = FutureProvider<String?>((_) async {
  try {
    return await appInfoChannel.invokeMethod<String>('version');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
});
