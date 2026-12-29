import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';

/// 막대 뒤에 깔리는 색 구간 (예: 움직임 없는 시간, 평소 수면)
class ChartBand {
  const ChartBand({required this.from, required this.to, required this.color});

  /// 시작·끝 막대 번호 (끝 포함하지 않음). 칸 중간이면 소수 (예: 6.5는 6번 칸의 가운데).
  final num from;
  final num to;
  final Color color;
}

/// 시간·날짜별 막대. `null` 값은 [emptyColor]의 낮은 막대로 그린다.
class AppBarChart extends StatelessWidget {
  const AppBarChart({
    super.key,
    required this.values,
    required this.height,
    this.color = AppColors.chart2,
    this.colorAt,
    this.emptyColor,
    this.bands = const [],
    this.gap = AppSpace.s3,
    this.maxValue,
    this.barWidth,
  });

  final List<double?> values;
  final double height;
  final Color color;
  final Color? Function(int index)? colorAt;
  final Color? emptyColor;
  final List<ChartBand> bands;
  final double gap;
  final double? maxValue;

  /// 정해진 막대 폭 (없으면 폭을 나눠 씀)
  final double? barWidth;

  @override
  Widget build(BuildContext context) {
    final maxY =
        maxValue ??
        values.whereType<double>().fold<double>(1, (m, v) => v > m ? v : m);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, c) {
          final n = values.length;
          if (n == 0) return const SizedBox.shrink();
          final slot = c.maxWidth / n;
          final width = barWidth ?? (c.maxWidth - gap * (n - 1)) / n;
          return Stack(
            children: [
              for (final b in bands)
                Positioned(
                  left: slot * b.from,
                  width: slot * (b.to - b.from),
                  top: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: b.color,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                  ),
                ),
              BarChart(
                BarChartData(
                  maxY: maxY,
                  minY: 0,
                  alignment: BarChartAlignment.spaceAround,
                  barTouchData: BarTouchData(enabled: false),
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: const FlTitlesData(show: false),
                  barGroups: [
                    for (var i = 0; i < n; i++)
                      if (values[i] != null || emptyColor != null)
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(
                              toY: values[i] ?? maxY * 0.06,
                              width: width,
                              color: values[i] == null
                                  ? emptyColor
                                  : (colorAt?.call(i) ?? color),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(AppRadius.xs + 1),
                              ),
                            ),
                          ],
                        )
                      else
                        BarChartGroupData(
                          x: i,
                          barRods: [
                            BarChartRodData(toY: 0, width: width, color: color),
                          ],
                        ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
