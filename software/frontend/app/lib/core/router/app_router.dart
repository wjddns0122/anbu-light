import 'package:go_router/go_router.dart';

import '../../features/activity/presentation/activity_screen.dart';
import '../../features/alerts/presentation/alert_closed_screen.dart';
import '../../features/alerts/presentation/alert_detail_screen.dart';
import '../../features/alerts/presentation/alert_list_screen.dart';
import '../../features/alerts/presentation/push_preview_screen.dart';
import '../../features/auth/presentation/login_code_screen.dart';
import '../../features/auth/presentation/login_email_screen.dart';
import '../../features/dev/dev_gallery_screen.dart';
import '../../features/device_registration/presentation/household_info_screen.dart';
import '../../features/device_registration/presentation/qr_scan_screen.dart';
import '../../features/device_registration/presentation/registration_done_screen.dart';
import '../../features/device_registration/presentation/voice_record_screen.dart';
import '../../features/device_registration/presentation/wifi_setup_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/onboarding/presentation/notification_permission_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/voice/presentation/family_voice_screen.dart';
import 'app_shell.dart';
import 'routes.dart';

GoRoute _page(String path, GoRouterWidgetBuilder builder) =>
    GoRoute(path: path, builder: builder);

final appRouter = GoRouter(
  initialLocation: Routes.login,
  routes: [
    // 로그인 · 처음 설정 · 기기 등록 (하단 탭 없음)
    _page(Routes.login, (_, _) => const LoginEmailScreen()),
    _page(Routes.loginCode, (_, _) => const LoginCodeScreen()),
    _page(Routes.notifications, (_, _) => const NotificationPermissionScreen()),
    _page(Routes.registerQr, (_, _) => const QrScanScreen()),
    _page(Routes.registerInfo, (_, _) => const HouseholdInfoScreen()),
    _page(Routes.registerWifi, (_, _) => const WifiSetupScreen()),
    _page(Routes.registerVoice, (_, _) => const VoiceRecordScreen()),
    _page(Routes.registerDone, (_, _) => const RegistrationDoneScreen()),

    // 개발용
    _page(Routes.dev, (_, _) => const DevGalleryScreen()),
    _page(Routes.devPush, (_, _) => const PushPreviewScreen()),

    // 하단 탭: 홈 · 알림 · 활동 · 설정
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppShell(navigationShell: shell),
      branches: [
        StatefulShellBranch(routes: [
          _page(Routes.home, (_, _) => const HomeScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: Routes.alerts,
            builder: (_, _) => const AlertListScreen(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, state) =>
                    AlertDetailScreen(alertId: state.pathParameters['id']!),
                routes: [
                  GoRoute(
                    path: 'closed',
                    builder: (_, state) =>
                        AlertClosedScreen(alertId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          _page(Routes.activity, (_, _) => const ActivityScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: Routes.settings,
            builder: (_, _) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'voice',
                builder: (_, _) => const FamilyVoiceScreen(),
                routes: [
                  GoRoute(
                    path: 'record',
                    builder: (_, _) =>
                        const VoiceRecordScreen(fromSettings: true),
                  ),
                ],
              ),
            ],
          ),
        ]),
      ],
    ),
  ],
);
