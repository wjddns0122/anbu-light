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
    this.trailing,
    this.onTap,
    this.showChevron = true,
    this.danger = false,
  });

  final AppIcons icon;
  final String label;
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
                child: Text(
                  label,
                  style: danger
                      ? AppText.body15.withColor(AppColors.red700)
                      : AppText.body15,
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

/// Figma 스위치 (44x24, 켜짐 primary)
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: AppSpace.s24,
      child: FittedBox(
        child: Switch(value: value, onChanged: onChanged),
      ),
    );
  }
}
