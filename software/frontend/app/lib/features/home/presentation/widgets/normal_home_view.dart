import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/form_fields.dart';
import '../../../../core/widgets/layout.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../../device_registration/domain/registration_models.dart';
import '../../domain/home_state.dart';
import 'status_summary.dart';

/// B1 홈 · 정상 (R2 ① 원본)
class NormalHomeView extends StatelessWidget {
  const NormalHomeView({super.key, required this.state, this.header});

  final NormalHome state;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      header: header,
      spacing: AppSpace.s10,
      children: [
        AppCard(
          child: Column(
            spacing: AppSpace.s14,
            children: [
              CardHeader(
                title: '움직임 없는 시간',
                subtitle: state.quietNote,
                // "정상"은 언제 기준인지 같이 쓴다 (README 디자인 규칙)
                trailing: TrailingTime(
                  state.checkedAt,
                  style: AppText.body13.medium,
                ),
              ),
              StatusSummaryRow(
                ring: [
                  RingSegment(state.quietFraction, AppColors.chart2),
                  RingSegment(1 - state.quietFraction, AppColors.muted),
                ],
                ringValue: state.quietLabel,
                ringCaption: state.thresholdLabel,
                title: '정상',
                titleColor: AppColors.green700,
                titleStyle: AppText.title20,
                line1: state.lastMotionText,
                line2: state.lastSeenText,
              ),
              const CardDivider(),
              _EnvRow(env: state.env),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s10,
            children: [
              CardHeader(title: '오늘 시간대별 움직임', subtitle: state.motionNote),
              // 기록이 없는 시간을 0과 가르려고 막대로 그린다 (I3 7절)
              AppBarChart(
                values: state.todayMotion,
                height: AppChart.h56,
                emptyColor: AppColors.zinc300,
              ),
              ChartAxis(labels: state.todayAxis),
              HelpLine(text: state.insight, icon: AppIcons.activity),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
            // 음성 바로 보내기 (F12)
            Expanded(
              child: AppButton(
                label: '음성 보내기',
                icon: AppIcons.mic,
                size: AppButtonSize.sm,
                variant: AppButtonVariant.outline,
                // 녹음하는 사이 더 급한 집이 생겨도 지금 보이는 집으로 보낸다
                onPressed: () => context.push(
                  Routes.voicePush,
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

class _EnvRow extends StatelessWidget {
  const _EnvRow({required this.env});

  final EnvTrend env;

  @override
  Widget build(BuildContext context) {
    Widget column(
      String label,
      String value,
      List<double?> data,
      Color color,
    ) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s4,
        children: [
          Text(
            env.staleLabel == null ? label : '$label · ${env.staleLabel}',
            style: AppText.caption12.muted,
          ),
          Text(value, style: AppText.title18.medium),
          FractionallySizedBox(
            widthFactor: 0.86,
            child: AppLineChart(
              height: AppChart.h26,
              series: [LineSeries(values: data, color: color)],
            ),
          ),
        ],
      ),
    );
    return Row(
      spacing: AppSpace.s12,
      children: [
        column(
          '실내 온도',
          env.temperatureLabel,
          env.temperatures,
          AppColors.chart1,
        ),
        column('습도', env.humidityLabel, env.humidities, AppColors.chart3),
      ],
    );
  }
}
