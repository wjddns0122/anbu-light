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
    this.minHeight = AppSize.buttonSm,
    this.wideTrailing = false,
  });

  final AppIcons icon;
  final String label;

  /// 이름 아래 작은 글
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;
  final bool danger;

  /// 줄의 최소 높이. 값을 고르는 줄(C6)은 누르는 곳을 48로 둔다.
  final double minHeight;

  /// 오른쪽 요소가 긴 글(요약)이면 true: 한 줄에 들어가면 이름과 양 끝에 두고,
  /// 글자를 키워 들어가지 않으면 이름 아래 줄로 내린다 (이름이 쪼개지지 않는다).
  final bool wideTrailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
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
              if (wideTrailing)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.s6),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpace.s12,
                      runSpacing: AppSpace.s2,
                      children: [
                        Text(label, style: AppText.body15),
                        ?trailing,
                      ],
                    ),
                  ),
                )
              else ...[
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
              ],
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
