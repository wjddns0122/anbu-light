import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/badges.dart';
import '../../../../core/widgets/charts/app_bar_chart.dart';
import '../../../../core/widgets/charts/app_line_chart.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/form_fields.dart';
import '../../../../core/widgets/layout.dart';
import '../../../../core/widgets/segmented_tabs.dart';
import '../../../home/data/home_presenter.dart' show tempLow;
import '../../../life_settings/data/life_settings_presenter.dart';
import '../../domain/activity_models.dart';

/// 하루 막대 수 (0시~24시)
const _dayHours = 24;

/// 값을 모두 담는 세로 범위. 기본 범위를 넘는 값이 있으면 넓힌다.
(double, double) _yRange(List<double?> values, double lo, double hi) {
  final v = values.whereType<double>();
  if (v.isEmpty) return (lo, hi);
  return (
    v.fold(lo, (m, x) => x - 1 < m ? x - 1 : m),
    v.fold(hi, (m, x) => x + 1 > m ? x + 1 : m),
  );
}

/// 주무시는 시간 [from]~[to](0시부터 분)을 하루 막대(시간 칸) 위의 띠로.
/// 자정을 넘으면 0시부터와 24시까지 두 띠다. 10분 단위라 칸 중간에서 끝날 수 있다.
List<ChartBand> _nightBands(int from, int to) {
  double at(int minute) => minute / 60;
  ChartBand band(double a, double b) =>
      ChartBand(from: a, to: b, color: AppColors.zinc100);
  return from < to
      ? [band(at(from), at(to))]
      : [if (to > 0) band(0, at(to)), band(at(from), _dayHours.toDouble())];
}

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
    final (tempLo, tempHi) = _yRange(d.temperatures, 12, 26);
    final (humLo, humHi) = _yRange(d.humidities, 20, 60);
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
              child: StatTile(
                large: true,
                label: '오늘 움직임',
                value: d.motionCount,
                note: d.motionCompare,
              ),
            ),
            Expanded(
              child: StatTile(
                large: true,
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
                subtitle: '${d.alias} · ${d.motionNote}',
                large: true,
                trailing: PillBadge(
                  label: d.statusBadge,
                  icon: d.live ? AppIcons.circleCheck : AppIcons.info,
                  tone: d.live ? BadgeTone.green : BadgeTone.zinc,
                ),
              ),
              // 기록이 없는 시간은 옅은 막대, 아직 오지 않은 시간은 비워 둔다 (I3 7절)
              AppBarChart(
                values: [
                  ...d.hourlyMotion,
                  for (var i = d.hourlyMotion.length; i < _dayHours; i++) 0,
                ],
                height: AppChart.h96,
                gap: AppSpace.s2,
                emptyColor: AppColors.zinc300,
                colorAt: (i) => i == d.nowIndex ? AppColors.chart4 : null,
                // 가구의 주무시는 시간 (F14, 수면을 판정하지는 않는다, I3 7절)
                bands: _nightBands(d.nightFrom, d.nightTo),
              ),
              const ChartAxis(labels: ['0시', '6시', '12시', '18시', '24시']),
              Wrap(
                spacing: AppSpace.s14,
                children: [
                  const LegendItem(color: AppColors.chart2, label: '움직임'),
                  const LegendItem(color: AppColors.zinc300, label: '기록 없음'),
                  LegendItem(
                    color: AppColors.zinc200,
                    label: '주무시는 시간 ${nightRangeShort(d.nightFrom, d.nightTo)}',
                  ),
                  const LegendItem(color: AppColors.chart4, label: '지금'),
                ],
              ),
              if (d.notice case final notice?)
                HelpLine(text: notice, icon: AppIcons.info),
            ],
          ),
        ),
        AppCard(
          child: Column(
            spacing: AppSpace.s8,
            children: [
              CardHeader(
                title: '온도 · 습도',
                subtitle: '오늘 시간별 평균',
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
                  minY: tempLo,
                  maxY: tempHi,
                  threshold: tempLow,
                  xMax: _dayHours - 1,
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
                  minY: humLo,
                  maxY: humHi,
                  xMax: _dayHours - 1,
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
              const ChartAxis(labels: ['0시', '6시', '12시', '18시', '24시']),
              Wrap(
                spacing: AppSpace.s14,
                runSpacing: AppSpace.s4,
                children: _env == 0
                    ? [
                        LegendItem(
                          color: AppColors.chart1,
                          label: d.temperatureNow,
                        ),
                        LegendItem(
                          color: AppColors.red400,
                          label: '${tempLow.round()}°C 아래 30분 → 알림',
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
      ],
    );
  }
}
