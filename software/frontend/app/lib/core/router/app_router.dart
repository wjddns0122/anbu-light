import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/activity/presentation/activity_screen.dart';
import '../../features/alerts/presentation/alert_closed_screen.dart';
import '../../features/alerts/presentation/alert_detail_screen.dart';
import '../../features/alerts/presentation/alert_list_screen.dart';
import '../../features/alerts/presentation/push_preview_screen.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../../features/auth/presentation/login_code_screen.dart';
import '../../features/auth/presentation/login_email_screen.dart';
import '../../features/dev/dev_gallery_screen.dart';
import '../../features/device_registration/domain/registration_models.dart';
import '../../features/device_registration/presentation/household_info_screen.dart';
import '../../features/device_registration/presentation/qr_scan_screen.dart';
import '../../features/device_registration/presentation/registration_done_screen.dart';
import '../../features/device_registration/presentation/voice_record_screen.dart';
import '../../features/device_registration/presentation/wifi_setup_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/life_settings/presentation/life_settings_screen.dart';
import '../../features/onboarding/presentation/notification_permission_screen.dart';
import '../../features/settings/presentation/my_profile_screen.dart';
import '../../features/settings/presentation/privacy_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../../features/text_size/presentation/text_size_providers.dart';
import '../../features/text_size/presentation/text_size_screen.dart';
import '../../features/voice/presentation/family_voice_screen.dart';
import '../../features/voice_push/presentation/voice_push_record_screen.dart';
import '../../features/voice_push/presentation/voice_push_status_screen.dart';
import 'app_shell.dart';
import 'routes.dart';

GoRoute _page(String path, GoRouterWidgetBuilder builder) =>
    GoRoute(path: path, builder: builder);

/// 로그인하지 않아도 열 수 있는 화면
/// 개발용 화면은 디버그 빌드에만 있다 (열면 mock 로그인 상태가 되므로 배포본에서 빼야 한다).
const _publicPaths = {
  Routes.textSize,
  Routes.login,
  Routes.loginCode,
  if (kDebugMode) ...{Routes.dev, Routes.devPush},
};

final appRouterProvider = Provider<GoRouter>((ref) {
  // 로그인 상태가 바뀌면 redirect를 다시 돌린다.
  final signedIn = ValueNotifier(ref.read(authSessionProvider));
  ref.listen(authSessionProvider, (_, v) => signedIn.value = v);

  final router = GoRouter(
    // 글자 크기를 아직 고르지 않았으면 그것부터 (A0).
    // 이 기기에 세션이 남아 있으면 다시 열 때 로그인을 건너뛴다.
    initialLocation: ref.read(textSizeProvider) == null
        ? Routes.textSize
        : signedIn.value
        ? Routes.home
        : Routes.login,
    refreshListenable: signedIn,
    redirect: (_, state) {
      final public = _publicPaths.contains(state.matchedLocation);
      return !signedIn.value && !public ? Routes.login : null;
    },
    routes: _routes,
  );
  ref.onDispose(() {
    router.dispose();
    signedIn.dispose();
  });
  return router;
});

/// 지금 화면 위에 알림 상세를 연다 (푸시를 누른 경우). 뒤로 가면 보던 화면이다.
/// 탭 화면 위에 하단 탭 없는 화면을 연 상태에서 탭 안의 경로를 또 열면 탭 틀이 두 번 쌓여
/// 알림이 보이지 않으므로, 그때는 탭 밖의 경로로 연다.
void pushAlertDetail(GoRouter router, String alertId) {
  final top = router.routerDelegate.currentConfiguration.matches.lastOrNull;
  router.push(
    top is ShellRouteMatch
        ? Routes.alertDetail(alertId)
        : Routes.alertOnTop(alertId),
  );
}

/// 음성을 받을 가구. 홈에서 누른 가구를 녹음·전달 상태 화면까지 그대로 넘긴다.
RegisteredHousehold? _household(GoRouterState state) => switch (state.extra) {
  final RegisteredHousehold h => h,
  _ => null,
};

final _routes = <RouteBase>[
  // 앱 바로가기·링크가 경로 없이 열면 홈으로 (로그인 전이면 redirect가 로그인으로 보낸다)
  GoRoute(path: '/', redirect: (_, _) => Routes.home),

  // 글자 크기 · 로그인 · 처음 설정 · 기기 등록 (하단 탭 없음)
  _page(Routes.textSize, (_, _) => const TextSizeScreen()),
  _page(Routes.login, (_, _) => const LoginEmailScreen()),
  _page(Routes.loginCode, (_, _) => const LoginCodeScreen()),
  _page(Routes.notifications, (_, _) => const NotificationPermissionScreen()),
  _page(Routes.registerQr, (_, _) => const QrScanScreen()),
  _page(Routes.registerInfo, (_, _) => const HouseholdInfoScreen()),
  _page(Routes.registerWifi, (_, _) => const WifiSetupScreen()),
  _page(Routes.registerVoice, (_, _) => const VoiceRecordScreen()),
  _page(Routes.registerDone, (_, _) => const RegistrationDoneScreen()),

  // 음성 바로 보내기 (F12, 하단 탭 없음)
  GoRoute(
    path: Routes.voicePush,
    builder: (_, state) => VoicePushRecordScreen(home: _household(state)),
  ),
  GoRoute(
    path: '${Routes.voicePush}/sent/:id',
    builder: (_, state) => VoicePushStatusScreen(
      pushId: state.pathParameters['id']!,
      home: _household(state),
    ),
  ),

  // 하단 탭 없는 화면 위에 여는 알림 상세
  _page(
    Routes.alertOnTop(':id'),
    (_, state) =>
        AlertDetailScreen(alertId: state.pathParameters['id']!, onTop: true),
  ),

  // 개발용
  if (kDebugMode) ...[
    _page(Routes.dev, (_, _) => const DevGalleryScreen()),
    _page(Routes.devPush, (_, _) => const PushPreviewScreen()),
  ],

  // 하단 탭: 홈 · 알림 · 활동 · 설정
  StatefulShellRoute.indexedStack(
    builder: (_, _, shell) => AppShell(navigationShell: shell),
    branches: [
      StatefulShellBranch(
        routes: [_page(Routes.home, (_, _) => const HomeScreen())],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: Routes.alerts,
            builder: (_, _) => const AlertListScreen(),
            routes: [
              GoRoute(
                path: 'closed/:id',
                builder: (_, state) =>
                    AlertClosedScreen(alertId: state.pathParameters['id']!),
              ),
              GoRoute(
                path: ':id',
                builder: (_, state) =>
                    AlertDetailScreen(alertId: state.pathParameters['id']!),
              ),
            ],
          ),
        ],
      ),
      StatefulShellBranch(
        routes: [_page(Routes.activity, (_, _) => const ActivityScreen())],
      ),
      StatefulShellBranch(
        routes: [
          GoRoute(
            path: Routes.settings,
            builder: (_, _) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'profile',
                builder: (_, _) => const MyProfileScreen(),
              ),
              GoRoute(
                path: 'wifi',
                builder: (_, _) => const WifiSetupScreen(fromSettings: true),
              ),
              GoRoute(
                path: 'text-size',
                builder: (_, _) => const TextSizeScreen(fromSettings: true),
              ),
              GoRoute(
                path: 'life',
                // 다른 가구로 열면 고치던 화면을 이어 쓰지 않는다
                builder: (_, state) => LifeSettingsScreen(
                  key: ValueKey(_household(state)?.householdId),
                  home: _household(state),
                ),
              ),
              GoRoute(
                path: 'notifications',
                builder: (_, _) =>
                    const NotificationPermissionScreen(fromSettings: true),
              ),
              GoRoute(
                path: 'privacy',
                builder: (_, _) => const PrivacyScreen(),
              ),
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
        ],
      ),
    ],
  ),
];
