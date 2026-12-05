import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/emergency_banner.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/alert_models.dart';
import 'alert_notice_card.dart';

/// B5 알림 상세 · 대답 없음 (R2 ② 원본)
class NoResponseDetailView extends StatelessWidget {
  const NoResponseDetailView({
    super.key,
    required this.alert,
    required this.onAcknowledge,
    required this.onChooseAnswer,
  });

  final NoResponseAlert alert;
  final VoidCallback onAcknowledge;
  final VoidCallback onChooseAnswer;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      spacing: AppSpace.s12,
      children: [
        AlertNoticeCard(
          icon: AppIcons.triangleAlert,
          title: alert.title,
          time: alert.time,
          description: alert.description,
        ),
        AppCard(
          child: Row(
            spacing: AppSpace.s16,
            children: [
              RingChart.progress(
                size: AppChart.ring88,
                fraction: alert.remainingFraction,
                color: AppColors.chart1,
                center: RingCenterLabel(
                  value: alert.remainingLabel,
                  caption: '남음',
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpace.s4,
                  children: [
                    Text(alert.deadlineTitle, style: AppText.body14.semibold),
                    Text(alert.deadlineNote, style: AppText.caption12.muted),
                  ],
                ),
              ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s10,
            children: [
              const CardHeader(
                title: '최근 24시간 움직임',
                subtitle: '시간별 감지 횟수 · 예시',
              ),
              AppBarChart(
                values: alert.motion,
                height: AppChart.h70,
                bands: [
                  ChartBand(
                    from: alert.quietFrom,
                    to: alert.motion.length,
                    color: AppColors.amber100,
                  ),
                ],
              ),
              ChartAxis(labels: alert.axis),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s8,
                  vertical: AppSpace.s4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.amber50,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpace.s6,
                  children: [
                    const AppIcon(
                      AppIcons.clock,
                      size: AppIconSize.sm,
                      color: AppColors.amber800,
                    ),
                    Flexible(
                      child: Text(
                        alert.quietNote,
                        style: AppText.caption12.withColor(AppColors.amber800),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Row(
          spacing: AppSpace.s8,
          children: [
            Expanded(
              child: AppButton(
                label: '확인했어요',
                icon: AppIcons.check,
                size: AppButtonSize.sm,
                onPressed: onAcknowledge,
              ),
            ),
            Expanded(
              child: AppButton(
                label: '전화 걸기',
                icon: AppIcons.phone,
                variant: AppButtonVariant.outline,
                size: AppButtonSize.sm,
                onPressed: () {},
              ),
            ),
          ],
        ),
        TextAction(
          label: '외출 · 방문 요청 등 다른 답 고르기',
          style: AppText.body13.medium,
          trailingIcon: AppIcons.chevronRight,
          onPressed: onChooseAnswer,
        ),
        const EmergencyBanner(),
      ],
    );
  }
}
