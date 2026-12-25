package kr.anbulight.anbu_guardian

import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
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
                if (call.method == "notificationStatus") {
                    result.success(notificationStatus())
                    return@setMethodCallHandler
                }
                val intent = when (call.method) {
                    "wifi" -> Intent(Settings.ACTION_WIFI_SETTINGS)
                    "app" -> appDetails()
                    "notifications" ->
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            appDetails()
                        }
                    "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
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

    private fun appDetails() = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.fromParts("package", packageName, null),
    )

    /** 알림이 올 수 있는지 (lib/features/onboarding/data/device_notification_setup_repository.dart) */
    private fun notificationStatus(): Map<String, Boolean> {
        val notifications = getSystemService(NotificationManager::class.java)
        val power = getSystemService(PowerManager::class.java)
        // 채널은 Android 8부터 있다. 앱이 켜질 때 만든다 (fcm_push_messaging.dart의 alertChannel).
        val channelOn = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            notifications.getNotificationChannel("anbu_alerts")
                .let {
                    it == null ||
                        (it.importance >= NotificationManager.IMPORTANCE_DEFAULT && it.sound != null)
                }
        return mapOf(
            "allowed" to notifications.areNotificationsEnabled(),
            "channel" to channelOn,
            "battery" to power.isIgnoringBatteryOptimizations(packageName),
            // 한 번 거절한 뒤에만 true다 (Android 13 이상)
            "askAgain" to shouldShowRequestPermissionRationale("android.permission.POST_NOTIFICATIONS"),
        )
    }
}
