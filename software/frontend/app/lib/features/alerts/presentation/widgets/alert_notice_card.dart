import 'package:flutter/widgets.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';

/// 빨간 바탕 알림 요약 (B5 "버튼 응답 없음", B6 "비상 버튼을 눌렀어요")
class AlertNoticeCard extends StatelessWidget {
  const AlertNoticeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.time,
    required this.description,
    this.strong = false,
  });

  final AppIcons icon;
  final String title;
  final String time;
  final String description;

  /// 제목 17 Bold (비상). 기본 16 SemiBold.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    const fg = AppColors.red700;
    return AppCard(
      color: AppColors.red50,
      borderColor: AppColors.red200,
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s6,
        children: [
          Row(
            spacing: AppSpace.s8,
            children: [
              AppIcon(icon, size: AppIconSize.lg, color: fg),
              Expanded(
                child: Text(
                  title,
                  style: (strong ? AppText.title17 : AppText.body16.semibold)
                      .withColor(fg),
                ),
              ),
              Text(
                time,
                style: (strong ? AppText.body13.medium : AppText.caption12)
                    .withColor(fg),
              ),
            ],
          ),
          Text(description, style: AppText.body13.paragraph.withColor(fg)),
        ],
      ),
    );
  }
}
