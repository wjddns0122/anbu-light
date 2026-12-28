import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_icon.dart';

enum AppButtonVariant { primary, outline, danger, ghost }

/// Figma 버튼 높이별 크기
enum AppButtonSize {
  /// 60, 18 Bold, 모서리 12 (B6 "119에 전화하기")
  xl(
    AppSize.buttonXl,
    18,
    FontWeight.w700,
    AppIconSize.xxl,
    AppRadius.xl,
    AppSpace.s16,
  ),

  /// 52, 16 SemiBold (화면 아래 주 버튼)
  lg(
    AppSize.buttonLg,
    16,
    FontWeight.w600,
    AppIconSize.lg,
    AppRadius.lg,
    AppSpace.s16,
  ),

  /// 48, 15 SemiBold
  md(
    AppSize.buttonMd,
    15,
    FontWeight.w600,
    AppIconSize.lg,
    AppRadius.lg,
    AppSpace.s16,
  ),

  /// 44, 14 Medium, 모서리 8 (홈·알림 카드 아래 버튼)
  sm(
    AppSize.buttonSm,
    14,
    FontWeight.w500,
    AppIconSize.md,
    AppRadius.md,
    AppSpace.s16,
  ),

  /// 34, 13 SemiBold
  xs(
    AppSize.buttonXs,
    13,
    FontWeight.w600,
    AppIconSize.sm,
    AppRadius.lg,
    AppSpace.s16,
  ),

  /// 32, 13 SemiBold, 좌우 12 (줄 안의 작은 버튼)
  xxs(
    AppSize.buttonXxs,
    13,
    FontWeight.w600,
    AppIconSize.sm,
    AppRadius.lg,
    AppSpace.s12,
  ),

  /// 28, 13 SemiBold, 좌우 10
  tiny(
    AppSize.buttonTiny,
    13,
    FontWeight.w600,
    AppIconSize.sm,
    AppRadius.lg,
    AppSpace.s10,
  );

  const AppButtonSize(
    this.height,
    this.fontSize,
    this.weight,
    this.iconSize,
    this.radius,
    this.horizontalPadding,
  );

  final double height;
  final double fontSize;
  final FontWeight weight;
  final double iconSize;
  final double radius;
  final double horizontalPadding;
}

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.lg,
    this.icon,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final AppButtonSize size;
  final AppIcons? icon;

  /// 부모 폭을 다 채울지
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final (bg, fg, border) = switch ((variant, enabled)) {
      (_, false) => (AppColors.muted, AppColors.mutedForeground, null),
      (AppButtonVariant.primary, _) => (
        AppColors.primary,
        AppColors.primaryForeground,
        null,
      ),
      (AppButtonVariant.outline, _) => (
        AppColors.background,
        AppColors.foreground,
        AppColors.border,
      ),
      (AppButtonVariant.danger, _) => (AppColors.red600, AppColors.white, null),
      (AppButtonVariant.ghost, _) => (
        Colors.transparent,
        AppColors.foreground,
        null,
      ),
    };
    final radius = BorderRadius.circular(size.radius);
    final style = TextStyle(
      fontFamily: AppText.fontFamily,
      fontSize: size.fontSize,
      fontWeight: size.weight,
      color: fg,
      height: 1.2,
    );

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: AppSpace.s8,
      children: [
        if (icon != null) AppIcon(icon!, size: size.iconSize, color: fg),
        // 글자를 키우면 줄을 바꾸고 버튼이 같이 커진다.
        Flexible(
          child: Text(label, style: style, textAlign: TextAlign.center),
        ),
      ],
    );

    final button = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: size.height,
        minWidth: expand ? double.infinity : 0,
      ),
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: border == null ? BorderSide.none : BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: size.horizontalPadding,
              vertical: AppSpace.s4,
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: content),
          ),
        ),
      ),
    );

    final semantic = Semantics(button: true, enabled: enabled, child: button);
    if (size.height >= AppSize.minTap) return semantic;
    // 디자인상 작은 버튼은 모양은 그대로 두고 누르는 곳만 48로 넓힌다.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: onPressed,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSize.minTap),
        child: Center(heightFactor: 1, child: semantic),
      ),
    );
  }
}

/// "나중에 할게요", "코드 다시 받기" 같은 글자만 있는 누름 영역
class TextAction extends StatelessWidget {
  const TextAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.style,
    this.trailingIcon,
    this.center = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final TextStyle? style;
  final AppIcons? trailingIcon;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final textStyle = style ?? AppText.body14.semibold.muted;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.minTap),
          child: Row(
            mainAxisSize: center ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: AppSpace.s4,
            children: [
              Flexible(child: Text(label, style: textStyle)),
              if (trailingIcon != null)
                AppIcon(
                  trailingIcon!,
                  size: AppIconSize.sm,
                  color: textStyle.color ?? AppColors.foreground,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
