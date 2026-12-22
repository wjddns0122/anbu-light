import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';

class LineSeries {
  const LineSeries({
    required this.values,
    required this.color,
    this.fill = false,
    this.endDot = false,
  });

  /// null이면 그 자리에서 선을 끊는다 (기록이 없는 시간)
  final List<double?> values;
  final Color color;

  /// 선 아래 옅은 영역 (Figma 22% / 18%)
  final bool fill;

  /// 마지막 점에 흰 테두리 동그라미
  final bool endDot;
}

/// 곡선 차트. 영역 차트·작은 선 차트·겹친 선 차트에 같이 쓴다.
/// x축은 0..(길이-1)로 펼친다. [xMax]를 주면 그만큼 비워 둔다(지금 이후).
class AppLineChart extends StatelessWidget {
  const AppLineChart({
    super.key,
    required this.series,
    required this.height,
    this.minY,
    this.maxY,
    this.gridLines = 0,
    this.threshold,
    this.thresholdColor = AppColors.red400,
    this.xMax,
    this.fillOpacity = 0.22,
  });

  final List<LineSeries> series;
  final double height;
  final double? minY;
  final double? maxY;

  /// 가로 눈금선 개수 (0이면 없음)
  final int gridLines;

  /// 점선 기준선 (예: 15°C)
  final double? threshold;
  final Color thresholdColor;
  final double? xMax;
  final double fillOpacity;

  @override
  Widget build(BuildContext context) {
    final all = [for (final s in series) ...s.values.whereType<double>()];
    // 기록이 아직 없는 가구 (새로 등록한 직후 등)
    if (all.isEmpty) return SizedBox(height: height);
    final lo = minY ?? all.reduce((a, b) => a < b ? a : b);
    // 값이 모두 같으면 위아래 폭이 0이 되므로 1만큼 벌린다.
    final hiRaw = maxY ?? all.reduce((a, b) => a > b ? a : b);
    final hi = hiRaw > lo ? hiRaw : lo + 1;
    final range = hi - lo;
    final longest = series
        .map((s) => s.values.length)
        .reduce((a, b) => a > b ? a : b);

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          // 점이 하나뿐이어도 가로 폭이 0이 되지 않게 한다.
          maxX: xMax ?? (longest > 1 ? longest - 1 : 1).toDouble(),
          minY: lo,
          maxY: hi,
          clipData: const FlClipData.none(),
          lineTouchData: const LineTouchData(enabled: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          gridData: FlGridData(
            show: gridLines > 0,
            drawVerticalLine: false,
            horizontalInterval: gridLines > 1 ? range / (gridLines - 1) : range,
            getDrawingHorizontalLine: (_) =>
                const FlLine(color: AppColors.border, strokeWidth: 1),
          ),
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (threshold != null)
                HorizontalLine(
                  y: threshold!,
                  color: thresholdColor,
                  strokeWidth: 1,
                  dashArray: const [4, 3],
                ),
            ],
          ),
          lineBarsData: [
            for (final s in series)
              LineChartBarData(
                spots: [
                  for (var i = 0; i < s.values.length; i++)
                    if (s.values[i] case final v?)
                      FlSpot(i.toDouble(), v)
                    else
                      FlSpot.nullSpot,
                ],
                isCurved: true,
                preventCurveOverShooting: true,
                color: s.color,
                barWidth: 2,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  show: s.endDot,
                  checkToShowDot: (spot, bar) => spot.x == bar.spots.last.x,
                  getDotPainter: (spot, percent, bar, index) =>
                      FlDotCirclePainter(
                        radius: AppSpace.s4,
                        color: s.color,
                        strokeWidth: AppSpace.s2,
                        strokeColor: AppColors.background,
                      ),
                ),
                belowBarData: BarAreaData(
                  show: s.fill,
                  color: s.color.withValues(alpha: fillOpacity),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
