import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/alert_notice_card.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/layout.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../domain/alert_models.dart';
import 'alert_actions.dart';
import 'emergency_detail.dart';
import 'timeline.dart';
import 'visit_result_card.dart';

/// 온도·연결 끊김 알림 상세 (Figma 없음). B5·B6과 같은 부품으로 만든다.
class InfoDetailView extends StatelessWidget {
  const InfoDetailView({
    super.key,
    required this.alert,
    required this.icon,
    required this.handlers,
  });

  final InfoAlert alert;
  final AppIcons icon;
  final AlertHandlers handlers;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      spacing: AppSpace.s12,
      children: [
        AlertNoticeCard(
          icon: icon,
          title: alert.title,
          time: alert.time,
          description: alert.description,
        ),
        if (alert.visit case final v?) VisitResultCard(visit: v),
        AppCard(child: Text(alert.guide, style: AppText.body14.paragraph)),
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
        if (alert.env != null) EnvNowCard(env: alert.env!),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s12,
            children: [
              Text('처리 기록', style: AppText.body13.semibold),
              for (final e in alert.timeline) TimelineRow(entry: e),
            ],
          ),
        ),
        AlertMoreActions(
          state: alert.state,
          staffed: alert.staffed,
          handlers: handlers,
        ),
      ],
    );
  }
}
