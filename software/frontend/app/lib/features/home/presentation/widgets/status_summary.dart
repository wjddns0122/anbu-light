import 'package:flutter/widgets.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/charts/chart_parts.dart';
import '../../../../core/widgets/charts/ring_chart.dart';

/// 줄 오른쪽 끝의 시각. 날짜가 붙거나 글자를 키워 길어지면 줄을 바꾼다.
class TrailingTime extends StatelessWidget {
  const TrailingTime(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: AppSize.trailingTime),
    child: Text(text, style: style, textAlign: TextAlign.end),
  );
}

/// 홈 카드 위쪽 공통 모양: 원형 차트(88) + 상태 글자 세 줄
class StatusSummaryRow extends StatelessWidget {
  const StatusSummaryRow({
    super.key,
    required this.ring,
    required this.ringValue,
    required this.ringCaption,
    required this.title,
    required this.titleColor,
    required this.line1,
    required this.line2,
    this.line2Prefix,
    this.ringValueStyle,
    this.titleStyle,
  });

  final List<RingSegment> ring;
  final String ringValue;
  final String ringCaption;
  final TextStyle? ringValueStyle;
  final String title;
  final Color titleColor;
  final TextStyle? titleStyle;
  final String line1;
  final String line2;
  final Widget? line2Prefix;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpace.s16,
      children: [
        RingChart(
          size: AppChart.ring88,
          segments: ring,
          center: RingCenterLabel(
            value: ringValue,
            caption: ringCaption,
            valueStyle: ringValueStyle,
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s4,
            children: [
              Text(
                title,
                style: (titleStyle ?? AppText.title22).withColor(titleColor),
              ),
              Text(line1, style: AppText.body14),
              Row(
                spacing: AppSpace.s4,
                children: [
                  ?line2Prefix,
                  Expanded(child: Text(line2, style: AppText.body13.muted)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
