import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/badges.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/layout.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../domain/home_state.dart';
import 'status_summary.dart';

/// B3 홈 · 연결 끊김 (10분 / 1시간 / 6시간 단계)
class OfflineHomeView extends StatelessWidget {
  const OfflineHomeView({super.key, required this.state, this.header});

  final OfflineHome state;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      header: header,
      spacing: AppSpace.s10,
      children: [
        AppCard(
          child: Column(
            spacing: AppSpace.s10,
            children: [
              StatusSummaryRow(
                ring: [
                  RingSegment(state.offlineFraction, AppColors.zinc500),
                  RingSegment(1 - state.offlineFraction, AppColors.muted),
                ],
                ringValue: state.offlineLabel,
                ringCaption: state.everSeen ? '끊긴 지' : '',
                ringValueStyle: AppText.body16.bold,
                title: state.title,
                titleColor: AppColors.zinc700,
                line1: state.sinceText,
                line2: state.note,
              ),
              if (state.escalation.isNotEmpty) const CardDivider(),
              for (final s in state.escalation) _EscalationRow(step: s),
            ],
          ),
        ),
        if (state.checklist.isNotEmpty)
          AppCard(
            child: Column(
              spacing: AppSpace.s6,
              children: [
                const CardHeader(
                  title: '이렇게 확인해 보세요',
                  subtitle: '위에서부터 차례로',
                  large: true,
                ),
                for (var i = 0; i < state.checklist.length; i++)
                  _ChecklistRow(
                    number: i + 1,
                    text: state.checklist[i],
                    action: state.everSeen && i == 0
                        ? AppButton(
                            label: '전화',
                            icon: AppIcons.phone,
                            size: AppButtonSize.tiny,
                            expand: false,
                            onPressed: () => callElder(
                              context,
                              householdId: state.householdId,
                              alias: state.alias,
                            ),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        if (state.everSeen) _LastRecordCard(record: state.lastRecord),
      ],
    );
  }
}

class _EscalationRow extends StatelessWidget {
  const _EscalationRow({required this.step});

  final EscalationStep step;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpace.s10,
      children: [
        IconCircle(
          size: AppSize.circle22,
          color: step.done ? AppColors.zinc200 : AppColors.background,
          borderColor: step.done ? null : AppColors.border,
          child: AppIcon(
            step.done ? AppIcons.check : AppIcons.hourglass,
            size: AppIconSize.xxs,
            color: step.done ? AppColors.zinc700 : AppColors.zinc500,
          ),
        ),
        Expanded(
          child: Text(
            step.label,
            style: step.done ? AppText.body13.medium : AppText.body13.muted,
          ),
        ),
        TrailingTime(
          step.time,
          style: step.done
              ? AppText.body13.medium
              : AppText.body13.medium.muted,
        ),
      ],
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({required this.number, required this.text, this.action});

  final int number;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.buttonTiny),
      child: Row(
        spacing: AppSpace.s10,
        children: [
          IconCircle(
            size: AppSize.circle22,
            child: Text('$number', style: AppText.caption11.bold),
          ),
          Expanded(child: Text(text, style: AppText.body14)),
          ?action,
        ],
      ),
    );
  }
}

class _LastRecordCard extends StatelessWidget {
  const _LastRecordCard({required this.record});

  final LastRecord record;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Column(
        spacing: AppSpace.s10,
        children: [
          Row(
            children: [
              Expanded(child: Text('마지막 기록', style: AppText.body13.semibold)),
              TrailingTime(
                record.timeLabel,
                style: AppText.caption12.medium.muted,
              ),
            ],
          ),
          Row(
            spacing: AppSpace.s8,
            children: [
              const AppIcon(
                AppIcons.thermometer,
                size: AppIconSize.md,
                color: AppColors.chart1,
              ),
              Expanded(
                child: Text(record.envText, style: AppText.body14.medium),
              ),
              if (record.warning != null)
                PillBadge(
                  label: record.warning!,
                  icon: AppIcons.triangleAlert,
                  tone: BadgeTone.amber,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
