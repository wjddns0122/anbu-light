import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// Figma "카드": 흰 바탕, 테두리 1, 모서리 12.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.s16),
    this.color = AppColors.card,
    this.borderColor = AppColors.border,
    this.radius = AppRadius.xl,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: borderColor == null
          ? BorderSide.none
          : BorderSide(color: borderColor!),
    );
    return Material(
      color: color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 카드 위쪽 제목 줄: 제목 + 설명 + 오른쪽 요소
class CardHeader extends StatelessWidget {
  const CardHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.large = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// 제목 15 SemiBold (기본 14 SemiBold)
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: AppSpace.s8,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: [
              Text(
                title,
                style: (large ? AppText.body15 : AppText.body14).semibold,
              ),
              if (subtitle != null)
                Text(subtitle!, style: AppText.caption12.muted),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// 줄 사이에 가는 선이 있는 목록 카드 (안쪽 여백 0)
class DividedCard extends StatelessWidget {
  const DividedCard({super.key, required this.children, this.header});

  final List<Widget> children;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[?header];
    for (var i = 0; i < children.length; i++) {
      if (i > 0 || header != null) {
        rows.add(
          const Divider(height: 1, thickness: 1, color: AppColors.border),
        );
      }
      rows.add(children[i]);
    }
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}

/// 카드 안 가로 구분선
class CardDivider extends StatelessWidget {
  const CardDivider({super.key});

  @override
  Widget build(BuildContext context) =>
      const Divider(height: 1, thickness: 1, color: AppColors.border);
}

/// 동그란 아이콘 바탕 (아이콘 원)
class IconCircle extends StatelessWidget {
  const IconCircle({
    super.key,
    required this.child,
    required this.size,
    this.color = AppColors.muted,
    this.borderColor,
  });

  final Widget child;
  final double size;
  final Color color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: child,
    );
  }
}

/// 글자만 있는 구간 제목 ("진행 중", "가구 · 기기")
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: AppText.body13.semibold.muted);
}

/// 작은 숫자 칸: 이름(11) + 값 + 덧붙임(11). C2 오늘 움직임, B8 걸린 시간 등.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.large = false,
  });

  final String label;
  final String value;
  final String? note;

  /// 값을 20 Bold로 (기본 18)
  final bool large;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s2,
        children: [
          Text(label, style: AppText.caption11.muted),
          Text(value, style: large ? AppText.title20 : AppText.title18),
          if (note != null) Text(note!, style: AppText.caption11.muted),
        ],
      ),
    );
  }
}
