import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';

class RingSegment {
  const RingSegment(this.value, this.color);
  final double value;
  final Color color;
}

/// Figma "원형 차트/원형 진행": 12시 방향부터 시계 방향으로 채우는 고리.
class RingChart extends StatelessWidget {
  const RingChart({
    super.key,
    required this.size,
    required this.segments,
    this.thicknessRatio = 0.2,
    this.center,
  });

  /// 한 색으로 [fraction]만큼 채우고 나머지는 muted
  RingChart.progress({
    super.key,
    required this.size,
    required double fraction,
    required Color color,
    Color trackColor = AppColors.muted,
    this.thicknessRatio = 0.2,
    this.center,
  }) : segments = [
          RingSegment(fraction.clamp(0, 1), color),
          if (fraction < 1) RingSegment(1 - fraction.clamp(0, 1), trackColor),
        ];

  final double size;
  final List<RingSegment> segments;

  /// 고리 두께 / 반지름 (Figma innerRadius 0.8 → 0.2)
  final double thicknessRatio;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    final thickness = size / 2 * thicknessRatio;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              startDegreeOffset: -90,
              sectionsSpace: 0,
              centerSpaceRadius: size / 2 - thickness,
              pieTouchData: PieTouchData(enabled: false),
              sections: [
                for (final s in segments)
                  if (s.value > 0)
                    PieChartSectionData(
                      value: s.value,
                      color: s.color,
                      radius: thickness,
                      showTitle: false,
                    ),
              ],
            ),
          ),
          ?center,
        ],
      ),
    );
  }
}
