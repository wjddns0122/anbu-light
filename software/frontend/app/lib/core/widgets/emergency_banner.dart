import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_icon.dart';

/// Figma "배너/119" (F7). 모든 화면 아래에 둔다.
class EmergencyBanner extends StatelessWidget {
  const EmergencyBanner({
    super.key,
    this.message = '응급 구조 서비스가 아닙니다.',
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s10,
      ),
      decoration: BoxDecoration(
        color: AppColors.red50,
        border: Border.all(color: AppColors.red200),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        spacing: AppSpace.s8,
        children: [
          const AppIcon(
            AppIcons.phone,
            size: AppIconSize.md,
            color: AppColors.red600,
          ),
          Text('위급하면 119', style: AppText.body14.bold.withColor(AppColors.red700)),
          Expanded(
            child: Text(
              message,
              style: AppText.body13.withColor(AppColors.red700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
