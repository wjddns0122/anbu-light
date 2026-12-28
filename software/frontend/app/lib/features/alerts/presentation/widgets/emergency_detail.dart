import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/emergency_banner.dart';
import '../../../../core/widgets/layout.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../domain/alert_models.dart';
import 'alert_actions.dart';
import '../../../../core/widgets/alert_notice_card.dart';
import 'timeline.dart';
import 'visit_result_card.dart';

/// B6 알림 상세 · 비상 버튼. 119 전화가 첫 버튼, 기기에서 취소 불가.
class EmergencyDetailView extends StatelessWidget {
  const EmergencyDetailView({
    super.key,
    required this.alert,
    required this.handlers,
  });

  final EmergencyAlert alert;
  final AlertHandlers handlers;

  @override
  Widget build(BuildContext context) {
    // 닫힌 알림에는 두지 않는다 (F7 위급할 때만)
    final call = alert.state != AlertState.closed;
    final callFirst = EmergencyCallButton.isFirst(context);
    return ScrollBody(
      spacing: AppSpace.s12,
      children: [
        if (call && callFirst) const EmergencyCallButton(),
        AlertNoticeCard(
          icon: AppIcons.siren,
          title: alert.title,
          time: alert.time,
          description: alert.description,
          strong: true,
        ),
        if (alert.visit case final v?) VisitResultCard(visit: v),
        if (call && !callFirst) const EmergencyCallButton(),
        Row(
          spacing: AppSpace.s8,
          children: [
            Expanded(
              child: AppButton(
                label: '어르신께 전화',
                icon: AppIcons.phone,
                variant: AppButtonVariant.outline,
                size: AppButtonSize.md,
                onPressed: () => callElder(
                  context,
                  householdId: alert.householdId,
                  alias: alert.alias,
                ),
              ),
            ),
            Expanded(
              child: AcknowledgeButton(
                state: alert.state,
                size: AppButtonSize.md,
                onPressed: handlers.onAcknowledge,
              ),
            ),
          ],
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s12,
            children: [
              Row(
                spacing: AppSpace.s14,
                children: [
                  RingChart.progress(
                    size: AppChart.ring72,
                    fraction: alert.elapsedFraction,
                    color: AppColors.red600,
                    thicknessRatio: 0.22,
                    center: RingCenterLabel(
                      value: alert.elapsedLabel,
                      caption: '지남',
                      valueStyle: AppText.body16.bold,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpace.s4,
                      children: [
                        Text(
                          alert.escalationTitle,
                          style: AppText.body15.semibold,
                        ),
                        Text(
                          alert.escalationNote,
                          style: AppText.caption12.muted,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const CardDivider(),
              for (final e in alert.timeline) TimelineRow(entry: e),
            ],
          ),
        ),
        EnvNowCard(env: alert.env),
        AlertMoreActions(
          state: alert.state,
          staffed: alert.staffed,
          handlers: handlers,
        ),
      ],
    );
  }
}

/// 지금 집 안 (온도·습도·움직임). 비상·온도·끊김 상세가 같이 쓴다.
class EnvNowCard extends StatelessWidget {
  const EnvNowCard({super.key, required this.env});

  final EnvNow env;

  @override
  Widget build(BuildContext context) {
    Widget cell(AppIcons icon, Color color, String label, String value) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: [
              Row(
                spacing: AppSpace.s4,
                children: [
                  AppIcon(icon, size: AppIconSize.sm, color: color),
                  Flexible(child: Text(label, style: AppText.caption11.muted)),
                ],
              ),
              Text(value, style: AppText.title17),
            ],
          ),
        );
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Column(
        spacing: AppSpace.s8,
        children: [
          Row(
            children: [
              Expanded(child: Text('지금 집 안', style: AppText.body13.semibold)),
              TrailingTime(env.receivedAt, style: AppText.caption12.muted),
            ],
          ),
          Row(
            spacing: AppSpace.s16,
            children: [
              cell(
                AppIcons.thermometer,
                AppColors.chart1,
                '실내 온도',
                env.temperature,
              ),
              cell(AppIcons.droplets, AppColors.chart3, '습도', env.humidity),
              cell(AppIcons.activity, AppColors.chart2, '움직임', env.motionAgo),
            ],
          ),
        ],
      ),
    );
  }
}
