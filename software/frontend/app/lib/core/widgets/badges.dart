import 'package:flutter/widgets.dart';

import '../domain/household_status.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_icon.dart';

/// 배지 색 묶음 (배경 / 테두리 / 글자)
enum BadgeTone {
  green(AppColors.green50, AppColors.green200, AppColors.green700),
  amber(AppColors.amber50, AppColors.amber200, AppColors.amber800),
  red(AppColors.red50, AppColors.red200, AppColors.red700),
  zinc(AppColors.zinc100, AppColors.zinc300, AppColors.zinc700),
  blue(AppColors.blue50, AppColors.blue200, AppColors.blue700),
  emergency(AppColors.red600, null, AppColors.white),
  secondary(AppColors.secondary, null, AppColors.foreground);

  const BadgeTone(this.background, this.border, this.foreground);
  final Color background;
  final Color? border;
  final Color foreground;
}

/// 작은 배지 (11 Medium, 아이콘 12). 예: "켜짐", "8시간+", "온도 낮음"
class PillBadge extends StatelessWidget {
  const PillBadge({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.square = false,
  });

  final String label;
  final BadgeTone tone;
  final AppIcons? icon;

  /// A6 "안부등 기기"처럼 모서리 6짜리 네모 배지
  final bool square;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s8,
        vertical: AppSpace.s2,
      ),
      decoration: BoxDecoration(
        color: tone.background,
        border: tone.border == null ? null : Border.all(color: tone.border!),
        borderRadius:
            BorderRadius.circular(square ? AppRadius.sm : AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpace.s4,
        children: [
          if (icon != null)
            AppIcon(icon!, size: AppIconSize.xs, color: tone.foreground),
          Text(label, style: AppText.caption11.medium.withColor(tone.foreground)),
        ],
      ),
    );
  }
}

/// Figma "상태 배지" 컴포넌트 (13 Medium, 아이콘 14). 색 + 글자 + 아이콘.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.status, {super.key});

  final HouseholdStatus status;

  static String labelOf(HouseholdStatus s) => switch (s) {
        HouseholdStatus.emergency => '비상',
        HouseholdStatus.alert => '알림',
        HouseholdStatus.offline => '연결 끊김',
        HouseholdStatus.checking => '확인 중',
        HouseholdStatus.normal => '정상',
      };

  static AppIcons iconOf(HouseholdStatus s) => switch (s) {
        HouseholdStatus.emergency => AppIcons.siren,
        HouseholdStatus.alert => AppIcons.triangleAlert,
        HouseholdStatus.offline => AppIcons.wifiOff,
        HouseholdStatus.checking => AppIcons.hourglass,
        HouseholdStatus.normal => AppIcons.circleCheck,
      };

  static BadgeTone toneOf(HouseholdStatus s) => switch (s) {
        HouseholdStatus.emergency => BadgeTone.emergency,
        HouseholdStatus.alert => BadgeTone.red,
        HouseholdStatus.offline => BadgeTone.zinc,
        HouseholdStatus.checking => BadgeTone.amber,
        HouseholdStatus.normal => BadgeTone.green,
      };

  @override
  Widget build(BuildContext context) {
    final tone = toneOf(status);
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s10,
        AppSpace.s4,
        AppSpace.s12,
        AppSpace.s4,
      ),
      decoration: BoxDecoration(
        color: tone.background,
        border: tone.border == null ? null : Border.all(color: tone.border!),
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpace.s6,
        children: [
          AppIcon(iconOf(status), size: AppIconSize.sm, color: tone.foreground),
          Text(
            labelOf(status),
            style: AppText.body13.medium.withColor(tone.foreground),
          ),
        ],
      ),
    );
  }
}
