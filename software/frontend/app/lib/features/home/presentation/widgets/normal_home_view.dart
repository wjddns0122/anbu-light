import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_actions.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/form_fields.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/home_state.dart';
import 'status_summary.dart';

/// B1 홈 · 정상 (R2 ① 원본)
class NormalHomeView extends StatelessWidget {
  const NormalHomeView({super.key, required this.state});

  final NormalHome state;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      spacing: AppSpace.s10,
      children: [
        AppCard(
          child: Column(
            spacing: AppSpace.s14,
            children: [
              CardHeader(
                title: '움직임 없는 시간',
                subtitle: '8시간이 되면 확인을 시작해요',
                // "정상"은 언제 기준인지 같이 쓴다 (README 디자인 규칙)
                trailing: Text(
                  '${state.checkedAt} 기준',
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
              const CardHeader(
                title: '오늘 시간대별 움직임',
                subtitle: '움직임 감지 횟수 · 예시',
              ),
              AppLineChart(
                height: AppChart.h56,
                gridLines: 4,
                minY: 0,
                series: [
                  LineSeries(
                    values: state.todayMotion,
                    color: AppColors.chart2,
                    fill: true,
                    endDot: true,
                  ),
                ],
              ),
              ChartAxis(labels: state.todayAxis),
              HelpLine(text: state.insight, icon: AppIcons.activity),
            ],
          ),
        ),
        AppButton(
          label: '전화 걸기',
          icon: AppIcons.phone,
          size: AppButtonSize.sm,
          onPressed: () => notReady(context),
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
    Widget column(String label, String value, List<double> data, Color color) =>
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s4,
            children: [
              Text(label, style: AppText.caption12.muted),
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
