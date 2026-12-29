import 'package:flutter/material.dart';

import '../../../../core/router/app_shell.dart';
import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/badges.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/form_fields.dart';
import '../../../../core/widgets/layout.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../../device_registration/domain/registration_models.dart';
import '../../domain/home_state.dart';
import 'status_summary.dart';

/// B2 홈 · 확인 중 (가족 목소리로 5분 간격 3번).
/// 색은 상태 배지와 같은 노랑 (README 디자인 규칙: 노랑 확인 요청).
class CheckingHomeView extends StatelessWidget {
  const CheckingHomeView({super.key, required this.state, this.header});

  final CheckingHome state;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      header: header,
      spacing: AppSpace.s12,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.s12,
            children: [
              StatusSummaryRow(
                ring: const [RingSegment(1, AppColors.amber500)],
                ringValue: state.elapsedLabel,
                ringCaption: state.elapsedCaption,
                ringValueStyle: AppText.body15.bold,
                title: '확인 중',
                titleColor: AppColors.amber800,
                line1: state.headline,
                line2: state.sinceText,
              ),
              const CardDivider(),
              Text('여쭤본 기록', style: AppText.body13.semibold),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: AppSpace.s8,
                  children: [
                    for (final a in state.attempts)
                      Expanded(child: _AttemptTile(attempt: a)),
                  ],
                ),
              ),
              HelpLine(text: state.note, icon: AppIcons.info),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s8,
            children: [
              CardHeader(
                title: '최근 24시간 움직임',
                subtitle: state.motionNote,
                large: true,
                trailing: PillBadge(
                  label: state.quietBadge,
                  tone: BadgeTone.amber,
                ),
              ),
              AppBarChart(
                values: state.motion,
                height: AppChart.h64,
                emptyColor: AppColors.zinc300,
                bands: [
                  ChartBand(
                    from: state.quietFrom,
                    to: state.motion.length,
                    color: AppColors.amber100,
                  ),
                ],
              ),
              ChartAxis(labels: state.axis),
            ],
          ),
        ),
        Row(
          spacing: AppSpace.s8,
          children: [
            Expanded(
              child: AppButton(
                label: '전화 걸기',
                icon: AppIcons.phone,
                size: AppButtonSize.sm,
                onPressed: () => callElder(
                  context,
                  householdId: state.householdId,
                  alias: state.alias,
                ),
              ),
            ),
            Expanded(
              child: AppButton(
                label: '외출 중이에요',
                variant: AppButtonVariant.outline,
                size: AppButtonSize.sm,
                // 외출·부재는 생활 시간(C6)에서 켠다 (F14)
                onPressed: () => openInSettings(
                  context,
                  Routes.settingsLife,
                  extra: RegisteredHousehold(
                    householdId: state.householdId,
                    alias: state.alias,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AttemptTile extends StatelessWidget {
  const _AttemptTile({required this.attempt});

  final AskAttempt attempt;

  @override
  Widget build(BuildContext context) {
    final fg = attempt.current ? AppColors.amber800 : null;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s10,
        vertical: AppSpace.s8,
      ),
      decoration: BoxDecoration(
        color: attempt.current ? AppColors.amber50 : AppColors.muted,
        border: attempt.current ? Border.all(color: AppColors.amber200) : null,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s2,
        children: [
          Text(
            attempt.title,
            style: AppText.caption12.semibold.withColor(
              fg ?? AppColors.foreground,
            ),
          ),
          Text(
            attempt.result,
            style: AppText.caption11.withColor(fg ?? AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }
}
