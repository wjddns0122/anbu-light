import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/router/routes.dart';
import 'core/theme/app_theme.dart';
import 'features/activity/presentation/activity_providers.dart';
import 'features/alerts/presentation/alert_providers.dart';
import 'features/auth/presentation/auth_providers.dart';
import 'features/home/presentation/home_providers.dart';
import 'features/life_settings/presentation/life_settings_providers.dart';
import 'features/device_registration/presentation/registration_providers.dart';
import 'features/push/presentation/push_providers.dart';
import 'features/text_size/presentation/text_size_scope.dart';
import 'features/settings/presentation/settings_providers.dart';
import 'features/voice/presentation/voice_providers.dart';

/// 홈·알림·활동을 서버에서 다시 읽는 간격 (I3 1절 5번)
const refreshEvery = Duration(minutes: 1);

class AnbuGuardianApp extends ConsumerStatefulWidget {
  const AnbuGuardianApp({super.key});

  @override
  ConsumerState<AnbuGuardianApp> createState() => _AnbuGuardianAppState();
}

class _AnbuGuardianAppState extends ConsumerState<AnbuGuardianApp> {
  StreamSubscription<String>? _opened;
  StreamSubscription<void>? _received;
  Timer? _tick;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    // 1분마다, 그리고 앱으로 돌아올 때 서버에서 다시 읽는다 (I3 1절 5번)
    _tick = Timer.periodic(refreshEvery, (_) => _refresh());
    _life = AppLifecycleListener(onResume: _refresh);

    // 로그인해 있는 동안 이 폰의 푸시 토큰을 서버에 등록해 둔다.
    ref.listenManual(authSessionProvider, (_, signedIn) {
      final sync = ref.read(pushTokenSyncProvider);
      signedIn ? sync.start() : sync.stop();
    }, fireImmediately: true);

    // 푸시를 눌러 열면 그 알림의 상세(F4)를 연다. 화면은 서버에서 다시 읽는다.
    final messaging = ref.read(pushMessagingProvider);
    _opened = messaging.openedAlertIds.listen(_openAlert);
    // 켜져 있을 때 비상 푸시가 오면 1분을 기다리지 않고 바로 다시 읽는다
    _received = messaging.received.listen((_) => _refresh());
    messaging.takeInitialAlertId().then((id) {
      if (id != null && mounted) _openAlert(id);
    });
  }

  void _refresh() {
    if (!ref.read(authSessionProvider)) return;
    // 앱이 뒤에 있는 동안은 읽지 않는다
    final life = WidgetsBinding.instance.lifecycleState;
    if (life != null && life != AppLifecycleState.resumed) return;
    ref.invalidate(homeStateProvider);
    ref.invalidate(alertListProvider);
    ref.invalidate(alertDetailProvider);
    ref.invalidate(closedAlertProvider);
    ref.invalidate(todayActivityProvider);
    ref.invalidate(weekActivityProvider);
    // 다른 가족이나 기관이 바꾼 생활 시간(외출 등)도 보이게 한다
    ref.invalidate(lifeSettingsProvider);
    // 탭에 남아 있는 화면이 한 번 읽지 못한 채로 멈추지 않게 한다
    ref.invalidate(registeredHouseholdProvider);
    ref.invalidate(familyVoiceProvider);
    ref.invalidate(myProfileProvider);
    ref.invalidate(guardianCountProvider);
    ref.invalidate(householdAliasesProvider);
  }

  /// 라우터가 첫 화면을 잡기 전에 열면 첫 화면에 덮이므로, 잡힌 뒤에 연다.
  /// 로그인 전이면 열지 않는다 (열면 라우터가 로그인 화면을 한 장 더 쌓는다).
  void _openAlert(String alertId) {
    if (!ref.read(authSessionProvider)) return;
    // 전에 열어 본 알림이어도 푸시로 열 때는 서버에서 다시 읽는다 (I3 1절 5번)
    ref.invalidate(alertDetailProvider(alertId));
    ref.invalidate(alertListProvider);
    ref.invalidate(homeStateProvider);
    final router = ref.read(appRouterProvider);
    final delegate = router.routerDelegate;
    void open() {
      // 시트나 묻는 창이 떠 있으면 알림이 그 아래에 열려 보이지 않는다
      delegate.navigatorKey.currentState?.popUntil((r) => r is! PopupRoute);
      router.push(Routes.alertDetail(alertId));
    }

    if (delegate.currentConfiguration.isNotEmpty) {
      open();
      return;
    }
    late final VoidCallback whenReady;
    whenReady = () {
      if (delegate.currentConfiguration.isEmpty) return;
      delegate.removeListener(whenReady);
      if (mounted) open();
    };
    delegate.addListener(whenReady);
  }

  @override
  void dispose() {
    _opened?.cancel();
    _received?.cancel();
    _tick?.cancel();
    _life?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '안부등',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      routerConfig: ref.watch(appRouterProvider),
      // 고른 글자 크기(F13, A0)를 모든 화면·시트·안내에 적용한다
      builder: (_, child) => TextSizeScope(child: child!),
    );
  }
}
