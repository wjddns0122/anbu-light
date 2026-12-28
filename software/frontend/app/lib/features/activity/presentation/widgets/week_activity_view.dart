import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';
import '../../../../core/widgets/form_fields.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/activity_models.dart';

/// C3 최근 활동 · 7일 (R2 ③ 원본)
class WeekActivityView extends StatelessWidget {
  const WeekActivityView({super.key, required this.data});

  final WeekActivity data;

  static Color _reasonColor(AlertReasonKind k) => switch (k) {
    AlertReasonKind.emergency => AppColors.red400,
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
                subtitle: data.motionNote,
                trailing: Text(data.average, style: AppText.caption12.medium),
              ),
              // 기록이 없는 날은 0이 아니라 옅은 막대로 그린다 (I3 7절)
              AppBarChart(
                values: data.dailyMotion,
                height: AppChart.h70,
                gap: AppSpace.s12,
                emptyColor: AppColors.zinc300,
                colorAt: (i) => i == todayIndex ? AppColors.chart3 : null,
              ),
              ChartAxis(labels: data.dayLabels, even: true),
              if (data.notice case final notice?)
                HelpLine(text: notice, icon: AppIcons.info),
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
                    values: _normalize(data.temperatures),
                    color: AppColors.chart1,
                  ),
                  LineSeries(
                    values: _normalize(data.humidities),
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
              CardHeader(title: '지난 30일 알림', subtitle: data.reasonNote),
              Row(
                spacing: AppSpace.s16,
                children: [
                  RingChart(
                    size: AppChart.ring76,
                    thicknessRatio: 0.38,
                    segments: data.reasonTotal == 0
                        ? const [RingSegment(1, AppColors.muted)]
                        : [
                            for (final r in data.reasons)
                              RingSegment(
                                r.count.toDouble(),
                                _reasonColor(r.kind),
                              ),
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
      ],
    );
  }

  /// 그 값들의 최저~최고를 0~1로. 기록이 없는 시간(null)은 그대로 둔다.
  static List<double?> _normalize(List<double?> v) {
    final known = v.whereType<double>();
    if (known.isEmpty) return v;
    final lo = known.reduce((a, b) => a < b ? a : b);
    final hi = known.reduce((a, b) => a > b ? a : b);
    // 폭이 1보다 좁으면 작은 차이를 부풀리지 않게 폭 1로 가운데에 둔다
    final range = hi - lo < 1 ? 1.0 : hi - lo;
    final base = hi - lo < 1 ? (lo + hi - range) / 2 : lo;
    return [for (final x in v) x == null ? null : (x - base) / range];
  }
}
