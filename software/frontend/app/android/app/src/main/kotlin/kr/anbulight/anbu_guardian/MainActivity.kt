package kr.anbulight.anbu_guardian

import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.WifiNetworkSpecifier
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())

    // 기기 설정용 와이파이 (A6). 아래 셋은 main thread에서만 바꾼다.
    private var deviceCallback: ConnectivityManager.NetworkCallback? = null
    private var deviceNetwork: Network? = null
    private var joinResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 깔린 앱의 버전 (lib/core/platform/app_version.dart)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kr.anbulight/app_info")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    else -> result.notImplemented()
                }
            }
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
        // 기기의 설정용 와이파이에 붙어 설정 API를 부른다
        // (lib/features/device_registration/data/platform_device_wifi_client.dart)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kr.anbulight/device_wifi")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "supported" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                    "join" ->
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            join(call.argument<String>("ssid")!!, result)
                        } else {
                            result.success(false)
                        }
                    "request" -> request(call, result)
                    "leave" -> {
                        leave()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        leave()
        super.onDestroy()
    }

    /** 시스템 확인 창을 띄워 비밀번호 없는 기기 AP에 붙는다. 다른 통신은 원래 망을 그대로 쓴다. */
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun join(ssid: String, result: MethodChannel.Result) {
        leave()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (deviceCallback !== this) return
                deviceNetwork = network
                finishJoin(true)
            }

            override fun onLost(network: Network) {
                if (deviceCallback === this) deviceNetwork = null
            }

            // 사용자가 취소했거나 기기를 찾지 못함
            override fun onUnavailable() {
                if (deviceCallback !== this) return
                deviceCallback = null // 시스템이 이미 해제했다
                finishJoin(false)
            }
        }
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(WifiNetworkSpecifier.Builder().setSsid(ssid).build())
            .build()
        joinResult = result
        deviceCallback = callback
        try {
            getSystemService(ConnectivityManager::class.java)
                .requestNetwork(request, callback, main, JOIN_TIMEOUT_MS)
        } catch (e: RuntimeException) {
            // Android 11.0의 권한 오류 등. 앱은 직접 연결 안내로 넘어간다.
            deviceCallback = null
            finishJoin(false)
        }
    }

    private fun finishJoin(joined: Boolean) {
        joinResult?.success(joined)
        joinResult = null
    }

    private fun leave() {
        val callback = deviceCallback
        deviceCallback = null
        deviceNetwork = null
        if (callback != null) {
            try {
                getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(callback)
            } catch (e: IllegalArgumentException) {
                // 이미 해제됨
            }
        }
        finishJoin(false)
    }

    /** 기기 AP로만 나가는 HTTP 요청. 본문(와이파이 비밀번호)은 기록하지 않는다. */
    private fun request(call: MethodCall, result: MethodChannel.Result) {
        val network = deviceNetwork
        if (network == null) {
            result.error("not_joined", null, null)
            return
        }
        val method = call.argument<String>("method")!!
        val path = call.argument<String>("path")!!
        val body = call.argument<String>("body")
        thread {
            var connection: HttpURLConnection? = null
            try {
                val c = network.openConnection(URL("http://192.168.4.1$path")) as HttpURLConnection
                connection = c
                c.requestMethod = method
                c.connectTimeout = HTTP_TIMEOUT_MS
                c.readTimeout = HTTP_TIMEOUT_MS
                c.useCaches = false
                c.instanceFollowRedirects = false
                if (body != null) {
                    val bytes = body.toByteArray(Charsets.UTF_8)
                    c.doOutput = true
                    c.setRequestProperty(
                        "Content-Type",
                        "application/x-www-form-urlencoded; charset=utf-8",
                    )
                    c.setFixedLengthStreamingMode(bytes.size)
                    c.outputStream.use { it.write(bytes) }
                }
                val status = c.responseCode
                val stream = if (status >= 400) c.errorStream else c.inputStream
                // 깨진 바이트(SSID)는 대체 문자로 바뀐다.
                val text = stream?.use { it.readBytes().toString(Charsets.UTF_8) } ?: ""
                main.post { result.success(mapOf("status" to status, "body" to text)) }
            } catch (e: IOException) {
                main.post { result.error("io", null, null) }
            } catch (e: RuntimeException) {
                main.post { result.error("io", null, null) }
            } finally {
                connection?.disconnect()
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

    private companion object {
        /** 확인 창에서 고르는 시간까지 */
        const val JOIN_TIMEOUT_MS = 30_000
        const val HTTP_TIMEOUT_MS = 5_000
    }
}
