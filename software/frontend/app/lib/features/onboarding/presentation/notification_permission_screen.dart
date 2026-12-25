import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../domain/notification_setup_models.dart';
import 'onboarding_providers.dart';

/// A3 알림 권한 (F5). "알림 허용하고 계속"이 Android 13 이상의 알림 권한을 묻는다.
/// 거절해도 다음 화면으로 간다 (설정에서 다시 켤 수 있다).
class NotificationPermissionScreen extends ConsumerStatefulWidget {
  const NotificationPermissionScreen({super.key});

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
    final items = ref.watch(notificationSetupProvider);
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

    Future<void> allowAndNext() async {
      try {
        await ref.read(pushMessagingProvider).requestPermission();
      } catch (_) {
        // 권한을 묻지 못해도 등록은 계속한다
      }
      if (context.mounted) await next();
    }

    return AppPage(
      bannerSide: AppSpace.s20,
      header: const BackTitleBar(title: '알림 받기'),
      body: AsyncBody(
        value: items,
        builder: (list) => ScrollBody(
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
              children: [for (final item in list) _SetupRow(item: item)],
            ),
            AppCard(
              padding: const EdgeInsets.all(AppSpace.s14),
              onTap: () => notReady(context),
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
            AppButton(
              label: _busy ? '확인하고 있어요' : '알림 허용하고 계속',
              onPressed: _busy ? null : () => _run(allowAndNext),
            ),
            TextAction(
              label: '나중에 할게요',
              onPressed: _busy ? null : () => _run(next),
            ),
          ],
        ),
      ),
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({required this.item});

  final NotificationSetupItem item;

  @override
  Widget build(BuildContext context) {
    final enabled = item.state == SetupItemState.enabled;
    return Padding(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          IconCircle(
            size: AppSize.circle32,
            color: enabled ? AppColors.green50 : AppColors.amber50,
            child: AppIcon(
              enabled ? AppIcons.check : AppIcons.triangleAlert,
              size: AppIconSize.md,
              color: enabled ? AppColors.green700 : AppColors.amber800,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s2,
              children: [
                Text(item.title, style: AppText.body15.semibold),
                Text(item.detail, style: AppText.caption12.muted),
              ],
            ),
          ),
          switch (item.state) {
            SetupItemState.enabled => const PillBadge(
              label: '켜짐',
              tone: BadgeTone.green,
            ),
            SetupItemState.needsAction => AppButton(
              label: '허용',
              size: AppButtonSize.xxs,
              expand: false,
              onPressed: () => notReady(context),
            ),
            SetupItemState.needsSettings => AppButton(
              label: '설정 열기',
              variant: AppButtonVariant.outline,
              size: AppButtonSize.xxs,
              expand: false,
              onPressed: () => notReady(context),
            ),
          },
        ],
      ),
    );
  }
}
