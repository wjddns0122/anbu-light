import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_icon.dart';

/// 설정 목록 한 줄 (높이 44): 아이콘 · 이름 · 오른쪽 요소 · 화살표
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.label,
    this.detail,
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.danger = false,
  });

  final AppIcons icon;
  final String label;

  /// 이름 아래 작은 글
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSize.buttonSm),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.s14),
          child: Row(
            spacing: AppSpace.s12,
            children: [
              AppIcon(
                icon,
                size: AppIconSize.lg,
                color: danger ? AppColors.red600 : AppColors.mutedForeground,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: danger
                          ? AppText.body15.withColor(AppColors.red700)
                          : AppText.body15,
                    ),
                    if (detail case final d?)
                      Text(d, style: AppText.caption12.muted),
                  ],
                ),
              ),
              ?trailing,
              if (showChevron)
                const AppIcon(
                  AppIcons.chevronRight,
                  size: AppIconSize.md,
                  color: AppColors.mutedForeground,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
