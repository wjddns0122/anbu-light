import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';
import 'features/activity/data/supabase_activity_repository.dart';
import 'features/activity/presentation/activity_providers.dart';
import 'features/alerts/data/supabase_alert_repository.dart';
import 'features/alerts/presentation/alert_providers.dart';
import 'features/auth/data/supabase_auth_repository.dart';
import 'features/auth/presentation/auth_providers.dart';
import 'features/device_registration/data/platform_device_wifi_client.dart';
import 'features/device_registration/data/supabase_registration_repository.dart';
import 'features/device_registration/presentation/registration_providers.dart';
import 'features/device_registration/presentation/widgets/camera_qr_scanner.dart';
import 'features/home/data/supabase_home_repository.dart';
import 'features/home/presentation/home_providers.dart';
import 'features/life_settings/data/supabase_life_settings_repository.dart';
import 'features/life_settings/presentation/life_settings_providers.dart';
import 'features/push/data/fcm_push_messaging.dart';
import 'features/push/data/supabase_push_token_registry.dart';
import 'features/push/domain/push_service.dart';
import 'features/push/presentation/push_providers.dart';
import 'features/calls/data/elder_phone_stores.dart';
import 'features/calls/presentation/call_elder.dart';
import 'features/onboarding/data/device_notification_setup_repository.dart';
import 'features/onboarding/presentation/onboarding_providers.dart';
import 'features/settings/data/supabase_settings_repository.dart';
import 'features/settings/presentation/settings_providers.dart';
import 'features/text_size/data/text_size_stores.dart';
import 'features/text_size/domain/text_size.dart';
import 'features/text_size/presentation/text_size_providers.dart';
import 'features/voice/data/device_voice_audio.dart';
import 'features/voice/data/supabase_voice_repository.dart';
import 'features/voice/presentation/voice_providers.dart';
import 'features/voice_push/data/supabase_voice_push_repository.dart';
import 'features/voice_push/presentation/voice_push_providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (SupabaseConfig.isSet) {
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
  } else if (kReleaseMode) {
    // 배포용 빌드가 가짜 로그인으로 나가지 않게 한다.
    throw StateError(
      'SUPABASE_URL·SUPABASE_PUBLISHABLE_KEY 없이 배포용으로 빌드했어요. '
      'README의 "Supabase 연결"을 보세요.',
    );
  }

  final push = await _startPush();
  final textSizes = PrefsTextSizeStore();
  final textSize = await _readTextSize(textSizes);

  runApp(
    ProviderScope(
      overrides: [
        // 주소와 키가 없으면(개발용) 가짜 로그인을 쓴다.
        if (SupabaseConfig.isSet)
          authRepositoryProvider.overrideWithValue(
            SupabaseAuthRepository(Supabase.instance.client.auth),
          ),
        // 홈(F3)·알림(F4)·활동(F8)·기기 등록(F10)·음성(F9)·설정은 서버와 연결했다.
        if (SupabaseConfig.isSet)
          homeRepositoryProvider.overrideWithValue(
            SupabaseHomeRepository(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          activityRepositoryProvider.overrideWithValue(
            SupabaseActivityRepository(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          alertRepositoryProvider.overrideWithValue(
            SupabaseAlertRepository(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          pushTokenRegistryProvider.overrideWithValue(
            SupabasePushTokenRegistry(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          registrationRepositoryProvider.overrideWithValue(
            SupabaseRegistrationRepository(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          voiceRepositoryProvider.overrideWithValue(
            SupabaseVoiceRepository(Supabase.instance.client),
          ),
        if (SupabaseConfig.isSet)
          settingsRepositoryProvider.overrideWithValue(
            SupabaseSettingsRepository(Supabase.instance.client),
          ),
        // 음성 바로 보내기(F12)
        if (SupabaseConfig.isSet)
          voicePushRepositoryProvider.overrideWithValue(
            SupabaseVoicePushRepository(Supabase.instance.client),
          ),
        // 생활 시간(F14). 서버(B14)가 아직 없으면 기본값을 읽기 전용으로 보인다.
        if (SupabaseConfig.isSet)
          lifeSettingsRepositoryProvider.overrideWithValue(
            SupabaseLifeSettingsRepository(Supabase.instance.client),
          ),
        elderPhoneStoreProvider.overrideWithValue(PrefsElderPhoneStore()),
        // 처음 켰으면(null) 로그인 전에 글자 크기를 묻는다 (A0)
        textSizeStoreProvider.overrideWithValue(textSizes),
        savedTextSizeProvider.overrideWithValue(textSize),
        if (!kIsWeb) ...[
          deviceWifiClientProvider.overrideWithValue(
            const PlatformDeviceWifiClient(),
          ),
          notificationSetupRepositoryProvider.overrideWithValue(
            const DeviceNotificationSetupRepository(),
          ),
          voiceRecorderProvider.overrideWithValue(DeviceVoiceRecorder.new),
          voicePlayerProvider.overrideWithValue(DeviceVoicePlayer.new),
          qrScannerProvider.overrideWithValue(
            (onCode) => CameraQrScanner(onCode: onCode),
          ),
        ],
        // Firebase 설정이 없으면(개발용) 푸시 없이 띄운다.
        if (push != null) pushMessagingProvider.overrideWithValue(push),
      ],
      child: const AnbuGuardianApp(),
    ),
  );
}

/// 고른 글자 크기. 읽지 못하면 처음처럼 다시 묻는다.
Future<TextSize?> _readTextSize(TextSizeStore store) async {
  try {
    return await store.read();
  } catch (_) {
    return null;
  }
}

/// 푸시(F5). Firebase 설정은 빌드할 때 `android/app/google-services.json`으로 들어간다
/// (README "Firebase 푸시"). 그 파일 없이 빌드했거나 Chrome이면 null.
Future<PushMessaging?> _startPush() async {
  if (kIsWeb) return null;
  try {
    await Firebase.initializeApp();
  } catch (e) {
    // 배포용 빌드가 푸시 없이 나가지 않게 한다.
    if (kReleaseMode) {
      throw StateError(
        'google-services.json 없이 배포용으로 빌드했어요. README의 "Firebase 푸시"를 보세요. ($e)',
      );
    }
    debugPrint('Firebase 설정 없음: 푸시 없이 띄움');
    return null;
  }
  return FcmPushMessaging.start();
}
