import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/system_settings.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../../../core/server_read.dart';
import '../../device_registration/presentation/registration_providers.dart';
import '../../push/presentation/push_providers.dart';
import 'onboarding_providers.dart';

/// A3 알림 권한 (F5). "알림 허용하고 계속"이 Android 13 이상의 알림 권한을 묻는다.
/// 거절해도 다음 화면으로 간다 (설정에서 다시 켤 수 있다).
class NotificationPermissionScreen extends ConsumerStatefulWidget {
  const NotificationPermissionScreen({super.key, this.fromSettings = false});

  /// 설정 > 알림 받기에서 연 경우 (다음 단계로 가는 버튼 없음)
  final bool fromSettings;

  @override
  ConsumerState<NotificationPermissionScreen> createState() =>
      _NotificationPermissionScreenState();
}

class _NotificationPermissionScreenState
    extends ConsumerState<NotificationPermissionScreen> {
  /// 서버의 대답을 기다리는 동안 다시 눌러 다음 화면이 두 번 열리지 않게 한다
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    await action();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(notificationStatusProvider);
    // 이미 가구가 있는 보호자(다시 로그인)는 기기 등록을 건너뛴다.
    Future<void> next() async {
      bool registered;
      try {
        registered = await ref
            .read(registrationRepositoryProvider)
            .hasHousehold()
            .timeout(serverTimeout);
      } catch (_) {
        registered = false; // 모르면 등록 화면으로. 거기서 건너뛸 수 있다
      }
      if (!context.mounted) return;
      if (registered) {
        context.go(Routes.home);
      } else {
        // 돌아올 때까지 기다리지 않는다
        unawaited(context.push(Routes.registerQr));
      }
    }

    Future<bool> allow() async {
      try {
        return await ref.read(pushMessagingProvider).requestPermission();
      } catch (_) {
        return false; // 권한을 묻지 못해도 등록은 계속한다
      }
    }

    Future<void> allowAndNext() async {
      await allow();
      if (context.mounted) await next();
    }

    // 두 번 거절하면 Android가 다시 묻지 않으므로 휴대폰 설정을 연다
    Future<void> allowHere() async {
      final allowed = await allow();
      var canAskAgain = false;
      try {
        final now = await ref.refresh(notificationStatusProvider.future);
        canAskAgain = now.canAskAgain;
      } catch (_) {
        // 상태를 모르면 휴대폰 설정에서 켜게 한다
      }
      if (!allowed && !canAskAgain && context.mounted) {
        await openNotificationSettings(context);
      }
    }

    Future<void> sendTest() async {
      bool shown;
      try {
        shown = await ref.read(pushMessagingProvider).showTest();
      } catch (_) {
        shown = false;
      }
      if (!context.mounted) return;
      showAppMessage(
        context,
        shown
            ? '시험 알림을 띄웠어요. 소리가 나는지 확인해 주세요.'
            : status.value?.allowed ?? false
            ? '시험 알림을 띄우지 못했어요. "중요 알림 소리"를 먼저 켜 주세요.'
            : '시험 알림을 띄우지 못했어요. 먼저 알림을 허용해 주세요.',
      );
    }

    return AppPage(
      bannerSide: AppSpace.s20,
      header: const BackTitleBar(title: '알림 받기'),
      body: AsyncBody(
        value: status,
        builder: (s) => ScrollBody(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s20,
            AppSpace.s8,
            AppSpace.s20,
            AppSpace.s16,
          ),
          spacing: AppSpace.s14,
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: IconCircle(
                size: AppSize.circle60,
                color: AppColors.amber50,
                borderColor: AppColors.amber200,
                child: AppIcon(
                  AppIcons.bell,
                  size: AppIconSize.huge,
                  color: AppColors.amber800,
                ),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s6,
              children: [
                Text('알림을 꼭 켜 주세요', style: AppText.title24),
                Text(
                  '어르신이 대답하지 않거나 비상 버튼을 누르면 바로 알려 드려요. 알림이 꺼져 있으면 놓칠 수 있어요.',
                  style: AppText.body15.muted.paragraph,
                ),
              ],
            ),
            DividedCard(
              children: [
                _SetupRow(
                  title: '알림 허용',
                  detail: 'Android 13 이상은 직접 허용해야 해요',
                  on: s.allowed,
                  action: '허용',
                  primary: true,
                  onPressed: _busy ? null : () => _run(allowHere),
                ),
                _SetupRow(
                  title: '중요 알림 채널',
                  detail: '소리·진동, 잠금 화면에 바로 표시',
                  on: s.channelOn,
                  action: '설정 열기',
                  onPressed: () => openNotificationSettings(context),
                ),
                _SetupRow(
                  title: '배터리 최적화 예외',
                  detail: '앱이 꺼져 있어도 알림을 받아요',
                  on: s.batteryExempt,
                  action: '설정 열기',
                  onPressed: () => openBatterySettings(context),
                ),
              ],
            ),
            AppCard(
              padding: const EdgeInsets.all(AppSpace.s14),
              onTap: _busy ? null : () => _run(sendTest),
              child: Row(
                spacing: AppSpace.s12,
                children: [
                  const AppIcon(
                    AppIcons.send,
                    size: AppIconSize.lg,
                    color: AppColors.mutedForeground,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpace.s2,
                      children: [
                        Text('시험 알림 보내기', style: AppText.body15.semibold),
                        Text(
                          '설정이 끝나면 눌러서 소리를 확인해요',
                          style: AppText.caption12.muted,
                        ),
                      ],
                    ),
                  ),
                  const AppIcon(
                    AppIcons.chevronRight,
                    size: AppIconSize.lg,
                    color: AppColors.mutedForeground,
                  ),
                ],
              ),
            ),
            const Spacer(),
            if (widget.fromSettings)
              AppButton(
                label: '휴대폰 알림 설정 열기',
                variant: AppButtonVariant.outline,
                onPressed: () => openNotificationSettings(context),
              )
            else ...[
              AppButton(
                label: _busy ? '확인하고 있어요' : '알림 허용하고 계속',
                onPressed: _busy ? null : () => _run(allowAndNext),
              ),
              TextAction(
                label: '나중에 할게요',
                onPressed: _busy ? null : () => _run(next),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({
    required this.title,
    required this.detail,
    required this.on,
    required this.action,
    required this.onPressed,
    this.primary = false,
  });

  final String title;
  final String detail;
  final bool on;

  /// 꺼져 있을 때 버튼 글
  final String action;
  final VoidCallback? onPressed;

  /// 먼저 할 일이면 검은 버튼 (A3 "허용")
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          IconCircle(
            size: AppSize.circle32,
            color: on ? AppColors.green50 : AppColors.amber50,
            child: AppIcon(
              on ? AppIcons.check : AppIcons.triangleAlert,
              size: AppIconSize.md,
              color: on ? AppColors.green700 : AppColors.amber800,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text(title, style: AppText.body15.semibold),
                Text(detail, style: AppText.caption12.muted),
              ],
            ),
          ),
          if (on)
            const PillBadge(label: '켜짐', tone: BadgeTone.green)
          else
            AppButton(
              label: action,
              variant: primary
                  ? AppButtonVariant.primary
                  : AppButtonVariant.outline,
              size: AppButtonSize.xxs,
              expand: false,
              onPressed: onPressed,
            ),
        ],
      ),
    );
  }
}
