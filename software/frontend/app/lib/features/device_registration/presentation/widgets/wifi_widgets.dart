import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/badges.dart';
import '../../domain/registration_models.dart';

/// A6 설치 순서 한 줄
class SetupStepRow extends StatelessWidget {
  const SetupStepRow({super.key, required this.number, required this.step});

  final int number;
  final SetupStep step;

  @override
  Widget build(BuildContext context) {
    final todo = step.state == SetupStepState.todo;
    final current = step.state == SetupStepState.current;
    return Container(
      color: current ? AppColors.muted : null,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s10,
      ),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          Container(
            width: AppSize.iconBox,
            height: AppSize.iconBox,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: switch (step.state) {
                SetupStepState.done => AppColors.chart2,
                SetupStepState.current => AppColors.primary,
                SetupStepState.todo => null,
              },
              border: todo ? Border.all(color: AppColors.border) : null,
            ),
            child: step.state == SetupStepState.done
                ? const AppIcon(
                    AppIcons.check,
                    size: AppIconSize.sm,
                    color: AppColors.white,
                  )
                : Text(
                    '$number',
                    style: AppText.caption12.bold.withColor(
                      current
                          ? AppColors.primaryForeground
                          : AppColors.mutedForeground,
                    ),
                  ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s1,
              children: [
                Text(
                  step.title,
                  style: todo
                      ? AppText.body14.medium.muted
                      : AppText.body14.semibold,
                ),
                Text(step.detail, style: AppText.caption12.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A6 주변 와이파이 한 줄
class WifiRow extends StatelessWidget {
  const WifiRow({super.key, required this.network, required this.onConnect});

  final WifiNetwork network;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final active = network.isDevice;
    final color = active ? AppColors.foreground : AppColors.mutedForeground;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s10,
      ),
      child: Row(
        spacing: AppSpace.s10,
        children: [
          AppIcon(AppIcons.wifi, size: AppIconSize.lg, color: color),
          Expanded(
            child: Row(
              spacing: AppSpace.s10,
              children: [
                Flexible(
                  child: Text(
                    network.ssid,
                    style: AppText.body14.medium.withColor(color),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (active)
                  const PillBadge(
                    label: '안부등 기기',
                    tone: BadgeTone.secondary,
                    square: true,
                  ),
              ],
            ),
          ),
          if (active)
            AppButton(
              label: '연결',
              size: AppButtonSize.tiny,
              expand: false,
              onPressed: onConnect,
            )
          else if (network.unsupported)
            const PillBadge(label: '5GHz 안 됨', tone: BadgeTone.amber)
          else
            const AppIcon(
              AppIcons.chevronRight,
              size: AppIconSize.md,
              color: AppColors.mutedForeground,
            ),
        ],
      ),
    );
  }
}
