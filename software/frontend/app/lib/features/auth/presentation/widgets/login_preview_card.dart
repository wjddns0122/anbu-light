import 'package:flutter/widgets.dart';

import '../../../../core/domain/household_status.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/badges.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../domain/auth_repository.dart';

/// A1 가운데 "이런 걸 볼 수 있어요" 미리보기 카드
class LoginPreviewCard extends StatelessWidget {
  const LoginPreviewCard({super.key, required this.preview});

  final LoginPreview preview;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Row(
        spacing: AppSpace.s14,
        children: [
          RingChart.progress(
            size: AppChart.ring64,
            fraction: preview.quietFraction,
            color: AppColors.chart2,
            center: RingCenterLabel(
              value: preview.quietLabel,
              caption: '/ 8시간',
              valueStyle: AppText.body14.bold,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s4,
              children: [
                Wrap(
                  spacing: AppSpace.s6,
                  runSpacing: AppSpace.s4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(preview.alias, style: AppText.body15.semibold),
                    PillBadge(
                      label: StatusBadge.labelOf(HouseholdStatus.normal),
                      icon: StatusBadge.iconOf(HouseholdStatus.normal),
                      tone: BadgeTone.green,
                    ),
                  ],
                ),
                Text(preview.lastSeenText, style: AppText.caption12.muted),
                AppBarChart(
                  values: preview.recentMotion,
                  height: AppChart.h22,
                  gap: AppSpace.s6,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
