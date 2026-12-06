import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_icon.dart';

/// Figma "입력칸": 높이 48, 모서리 10, 테두리 input(1) / 포커스 ring(2)
class AppTextField extends StatelessWidget {
  const AppTextField({
    super.key,
    this.controller,
    this.hint,
    this.icon,
    this.keyboardType,
    this.autofocus = false,
    this.onChanged,
  });

  final TextEditingController? controller;
  final String? hint;
  final AppIcons? icon;
  final TextInputType? keyboardType;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(AppRadius.lg),
    borderSide: BorderSide(color: color, width: width),
  );

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.input),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: AppText.body15,
        textAlignVertical: TextAlignVertical.center,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: AppText.body15.muted,
          filled: true,
          fillColor: AppColors.background,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s12,
            vertical: AppSpace.s14,
          ),
          prefixIcon: icon == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(
                    left: AppSpace.s12,
                    right: AppSpace.s8,
                  ),
                  child: AppIcon(
                    icon!,
                    size: AppIconSize.lg,
                    color: AppColors.mutedForeground,
                  ),
                ),
          prefixIconConstraints: const BoxConstraints(),
          enabledBorder: _border(AppColors.input, 1),
          focusedBorder: _border(AppColors.ring, 2),
          border: _border(AppColors.input, 1),
        ),
      ),
    );
  }
}

/// 입력칸 위 라벨 (14 SemiBold) + 입력칸 + 아래 안내
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.field,
    this.help,
    this.helpIcon,
  });

  final String label;
  final Widget field;
  final String? help;
  final AppIcons? helpIcon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.s6,
      children: [
        Text(label, style: AppText.body14.semibold),
        field,
        if (help != null) HelpLine(text: help!, icon: helpIcon),
      ],
    );
  }
}

/// 회색 아이콘 + 작은 안내 문구 한 줄
class HelpLine extends StatelessWidget {
  const HelpLine({
    super.key,
    required this.text,
    this.icon,
    this.style,
    this.iconSize = AppIconSize.sm,
  });

  final String text;
  final AppIcons? icon;
  final TextStyle? style;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpace.s6,
      children: [
        if (icon != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.s1),
            child: AppIcon(
              icon!,
              size: iconSize,
              color: style?.color ?? AppColors.mutedForeground,
            ),
          ),
        Expanded(child: Text(text, style: style ?? AppText.caption12.muted)),
      ],
    );
  }
}

/// 둥근 선택 칩 (A5 어르신과의 관계)
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primaryForeground : AppColors.foreground;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primary : AppColors.background,
        shape: StadiumBorder(
          side: selected
              ? BorderSide.none
              : const BorderSide(color: AppColors.border),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSpace.s36),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.s14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpace.s4,
              children: [
                if (selected)
                  AppIcon(AppIcons.check, size: AppIconSize.sm, color: fg),
                Text(label, style: AppText.body14.medium.withColor(fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
