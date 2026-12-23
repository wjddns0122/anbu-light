import 'package:flutter/widgets.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/alert_models.dart';

Color timelineColor(TimelineTone tone) => switch (tone) {
  TimelineTone.neutral => AppColors.zinc400,
  TimelineTone.motion => AppColors.chart2,
  TimelineTone.emergency => AppColors.red600,
  TimelineTone.acknowledged => AppColors.amber500,
  TimelineTone.closed => AppColors.green600,
};

/// 점 + 시각 + 내용 한 줄 (B6 처리 순서, B8 처리 기록)
class TimelineRow extends StatelessWidget {
  const TimelineRow({super.key, required this.entry});

  final TimelineEntry entry;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpace.s10,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.s4),
          child: Container(
            width: AppSpace.s8,
            height: AppSpace.s8,
            decoration: BoxDecoration(
              color: timelineColor(entry.tone),
              shape: BoxShape.circle,
            ),
          ),
        ),
        TrailingTime(
          entry.time,
          style: AppText.body13.semibold,
          textAlign: TextAlign.start,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s1,
            children: [
              Text(
                entry.label,
                style: entry.detail == null && entry.tone != TimelineTone.closed
                    ? AppText.body13.muted
                    : AppText.body13,
              ),
              if (entry.detail != null)
                Text(entry.detail!, style: AppText.caption11.muted),
            ],
          ),
        ),
      ],
    );
  }
}
