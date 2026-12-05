import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/badges.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/emergency_banner.dart';
import '../../../../core/widgets/layout.dart';
import '../../../../core/widgets/segmented_tabs.dart';
import '../../domain/activity_models.dart';

/// C2 최근 활동 · 오늘
class TodayActivityView extends StatefulWidget {
  const TodayActivityView({super.key, required this.data});

  final TodayActivity data;

  @override
  State<TodayActivityView> createState() => _TodayActivityViewState();
}

class _TodayActivityViewState extends State<TodayActivityView> {
  /// 0 온도 · 1 습도
  int _env = 0;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return ScrollBody(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s16,
        0,
        AppSpace.s16,
        AppSpace.s12,
      ),
      children: [
        Row(
          spacing: AppSpace.s8,
          children: [
            Expanded(
              child: _StatTile(
                label: '오늘 움직임',
                value: d.motionCount,
                note: d.motionCompare,
              ),
            ),
            Expanded(
              child: _StatTile(
                label: '가장 길게 쉰 시간',
                value: d.longestRest,
                note: d.longestRestRange,
              ),
            ),
          ],
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s8,
            children: [
              CardHeader(
                title: '오늘 시간대별 움직임',
                subtitle: '하계동 E · 카메라·마이크 없이 횟수만',
                large: true,
                trailing: PillBadge(
                  label: d.statusBadge,
                  icon: AppIcons.circleCheck,
                  tone: BadgeTone.green,
                ),
              ),
              AppBarChart(
                values: d.hourlyMotion,
                height: AppChart.h96,
                gap: AppSpace.s2,
                colorAt: (i) => i == d.nowIndex ? AppColors.chart4 : null,
                bands: [
                  ChartBand(
                    from: d.sleepFrom,
                    to: d.sleepTo,
                    color: AppColors.zinc100,
                  ),
                ],
              ),
              const ChartAxis(labels: ['0시', '6시', '12시', '18시', '24시']),
              const Wrap(
                spacing: AppSpace.s14,
                children: [
                  LegendItem(color: AppColors.chart2, label: '움직임'),
                  LegendItem(color: AppColors.zinc200, label: '평소 수면'),
                  LegendItem(color: AppColors.chart4, label: '지금'),
                ],
              ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s8,
            children: [
              CardHeader(
                title: '온도 · 습도',
                subtitle: '오늘 30분 평균',
                large: true,
                trailing: SegmentedTabs(
                  labels: const ['온도', '습도'],
                  selectedIndex: _env,
                  onChanged: (i) => setState(() => _env = i),
                ),
              ),
              if (_env == 0)
                AppLineChart(
                  height: AppChart.h80,
                  minY: 12,
                  maxY: 26,
                  threshold: d.lowTemperatureLimit,
                  xMax: 23,
                  fillOpacity: 0.18,
                  series: [
                    LineSeries(
                      values: d.temperatures,
                      color: AppColors.chart1,
                      fill: true,
                      endDot: true,
                    ),
                  ],
                )
              else
                AppLineChart(
                  height: AppChart.h80,
                  minY: 20,
                  maxY: 60,
                  xMax: 23,
                  fillOpacity: 0.18,
                  series: [
                    LineSeries(
                      values: d.humidities,
                      color: AppColors.chart3,
                      fill: true,
                      endDot: true,
                    ),
                  ],
                ),
              const ChartAxis(labels: ['0시', '3시', '6시', '9시', '지금']),
              Wrap(
                spacing: AppSpace.s14,
                runSpacing: AppSpace.s4,
                children: _env == 0
                    ? [
                        LegendItem(
                          color: AppColors.chart1,
                          label: d.temperatureNow,
                        ),
                        const LegendItem(
                          color: AppColors.red400,
                          label: '15°C 아래 30분 → 알림',
                        ),
                      ]
                    : [
                        LegendItem(
                          color: AppColors.chart3,
                          label: d.humidityNow,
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
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.note,
  });

  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s2,
        children: [
          Text(label, style: AppText.caption11.muted),
          Text(value, style: AppText.title20),
          Text(note, style: AppText.caption11.muted),
        ],
      ),
    );
  }
}
