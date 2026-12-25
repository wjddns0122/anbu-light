package kr.anbulight.anbu_guardian

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 휴대폰 설정 화면 열기 (lib/core/platform/system_settings.dart)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kr.anbulight/system_settings")
            .setMethodCallHandler { call, result ->
                val intent = when (call.method) {
                    "wifi" -> Intent(Settings.ACTION_WIFI_SETTINGS)
                    "app" -> Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    )
                    else -> null
                }
                if (intent == null) {
                    result.notImplemented()
                } else {
                    try {
                        startActivity(intent)
                        result.success(null)
                    } catch (e: ActivityNotFoundException) {
                        result.error("unavailable", null, null)
                    }
                }
            }
    }
}
