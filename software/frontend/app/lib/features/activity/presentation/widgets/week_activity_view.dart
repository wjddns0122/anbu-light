import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/emergency_banner.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/activity_models.dart';

/// C3 최근 활동 · 7일 (R2 ③ 원본)
class WeekActivityView extends StatelessWidget {
  const WeekActivityView({super.key, required this.data});

  final WeekActivity data;

  static Color _reasonColor(AlertReasonKind k) => switch (k) {
    AlertReasonKind.temperature => AppColors.chart1,
    AlertReasonKind.noResponse => AppColors.chart2,
    AlertReasonKind.offline => AppColors.muted,
  };

  @override
  Widget build(BuildContext context) {
    final todayIndex = data.dailyMotion.length - 1;
    return ScrollBody(
      children: [
        AppCard(
          child: Column(
            spacing: AppSpace.s10,
            children: [
              CardHeader(
                title: '7일 움직임',
                subtitle: '하루 감지 횟수 · 예시',
                trailing: Text(data.average, style: AppText.caption12.medium),
              ),
              AppBarChart(
                values: data.dailyMotion,
                height: AppChart.h70,
                gap: AppSpace.s12,
                colorAt: (i) => i == todayIndex ? AppColors.chart3 : null,
              ),
              ChartAxis(labels: data.dayLabels, even: true),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s10,
            children: [
              const CardHeader(title: '온도 · 습도', subtitle: '최근 7일 · 시간별 평균'),
              // 온도(°C)와 습도(%)를 같은 높이에 겹쳐 보이도록 각각 0~1로 맞춘다.
              AppLineChart(
                height: AppChart.h70,
                gridLines: 3,
                minY: 0,
                maxY: 1,
                series: [
                  LineSeries(
                    values: _normalize(data.temperatures, 20, 25),
                    color: AppColors.chart1,
                  ),
                  LineSeries(
                    values: _normalize(data.humidities, 38, 47),
                    color: AppColors.chart3,
                  ),
                ],
              ),
              Wrap(
                spacing: AppSpace.s16,
                children: [
                  LegendItem(
                    color: AppColors.chart1,
                    label: data.temperatureRange,
                  ),
                  LegendItem(
                    color: AppColors.chart3,
                    label: data.humidityRange,
                  ),
                ],
              ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s12,
            children: [
              const CardHeader(title: '지난 30일 알림', subtitle: '알림이 온 이유'),
              Row(
                spacing: AppSpace.s16,
                children: [
                  RingChart(
                    size: AppChart.ring76,
                    thicknessRatio: 0.38,
                    segments: [
                      for (final r in data.reasons)
                        RingSegment(r.count.toDouble(), _reasonColor(r.kind)),
                    ],
                    center: Text(
                      '${data.reasonTotal}건',
                      style: AppText.body15.medium,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      spacing: AppSpace.s8,
                      children: [
                        for (final r in data.reasons)
                          LegendItem(
                            color: _reasonColor(r.kind),
                            label: r.label,
                            value: '${r.count}',
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Spacer(),
        const EmergencyBanner(),
      ],
    );
  }

  static List<double> _normalize(List<double> v, double lo, double hi) => [
    for (final x in v) ((x - lo) / (hi - lo)).clamp(0, 1),
  ];
}
