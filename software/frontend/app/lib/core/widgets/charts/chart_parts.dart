import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_spacing.dart';
import '../../theme/app_typography.dart';

/// 차트 아래 시간 축 글자 (양 끝 맞춤 또는 칸마다 가운데)
class ChartAxis extends StatelessWidget {
  const ChartAxis({super.key, required this.labels, this.even = false});

  final List<String> labels;

  /// 막대마다 하나씩 가운데 맞춤 (C3 요일)
  final bool even;

  @override
  Widget build(BuildContext context) {
    final style = AppText.caption11.muted;
    if (even) {
      return Row(
        children: [
          for (final l in labels)
            Expanded(
              child: Text(l, style: style, textAlign: TextAlign.center),
            ),
        ],
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // 글자를 키워 한 줄에 다 들어가지 않으면 그만큼만 줄인다
        for (final l in labels)
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(l, style: style),
            ),
          ),
      ],
    );
  }
}

/// 범례 한 칸: 네모 색 + 글자 (+ 오른쪽 값)
class LegendItem extends StatelessWidget {
  const LegendItem({
    super.key,
    required this.color,
    required this.label,
    this.value,
  });

  final Color color;
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final row = <Widget>[
      Container(
        width: AppSpace.s10,
        height: AppSpace.s10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppRadius.tiny),
        ),
      ),
      if (value == null)
        Flexible(child: Text(label, style: AppText.caption12.muted))
      else ...[
        Expanded(child: Text(label, style: AppText.caption12.muted)),
        Text(value!, style: AppText.caption12.medium),
      ],
    ];
    return Row(
      mainAxisSize: value == null ? MainAxisSize.min : MainAxisSize.max,
      spacing: AppSpace.s8,
      children: row,
    );
  }
}

/// 녹음 파형: 막대 높이(0~1)와 재생된 위치까지 색을 바꿔 그린다.
class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    required this.levels,
    required this.height,
    this.activeCount,
    this.activeColor = AppColors.chart2,
    this.inactiveColor = AppColors.zinc300,
  });

  final List<double> levels;
  final double height;

  /// 앞에서부터 몇 개를 강조색으로 (없으면 전부)
  final int? activeCount;
  final Color activeColor;
  final Color inactiveColor;

  @override
  Widget build(BuildContext context) {
    final active = activeCount ?? levels.length;
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        spacing: AppSpace.s2,
        children: [
          for (var i = 0; i < levels.length; i++)
            Expanded(
              child: Container(
                height: (height * levels[i]).clamp(AppSpace.s4, height),
                decoration: BoxDecoration(
                  color: i < active ? activeColor : inactiveColor,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 원형 차트 가운데 글자 두 줄 ("2분" / "/ 8시간")
class RingCenterLabel extends StatelessWidget {
  const RingCenterLabel({
    super.key,
    required this.value,
    required this.caption,
    this.valueStyle,
  });

  final String value;
  final String caption;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    // 원 안에 들어가야 하므로 글자를 키우면 원에 맞게 줄인다.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: valueStyle ?? AppText.title18.medium),
          Text(
            caption,
            style: AppText.caption11.withColor(AppColors.mutedForeground),
          ),
        ],
      ),
    );
  }
}
