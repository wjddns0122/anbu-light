import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    this.maxLength,
    this.exact = false,
    this.onChanged,
    this.obscureText = false,
    this.suffix,
    this.error = false,
  });

  final TextEditingController? controller;
  final String? hint;
  final AppIcons? icon;
  final TextInputType? keyboardType;
  final bool autofocus;

  /// 이보다 길게 쓰지 못한다
  final int? maxLength;

  /// 라벨을 보고 그대로 넣는 값(기기 번호, 등록 코드, 와이파이 비밀번호). 키보드가 고치거나 추천 단어로
  /// 기억하지 않게 한다.
  final bool exact;
  final ValueChanged<String>? onChanged;

  /// 글자를 가린다 (비밀번호)
  final bool obscureText;

  /// 입력칸 오른쪽 끝 (예: 비밀번호 보기 버튼)
  final Widget? suffix;

  /// 틀린 값이면 빨간 테두리 (A6-2 비밀번호 틀림)
  final bool error;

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
        obscureText: obscureText,
        autocorrect: !exact,
        enableSuggestions: !exact,
        enableIMEPersonalizedLearning: !exact,
        inputFormatters: [
          if (maxLength != null) LengthLimitingTextInputFormatter(maxLength),
        ],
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
          suffixIcon: suffix,
          enabledBorder: error
              ? _border(AppColors.red700, 2)
              : _border(AppColors.input, 1),
          focusedBorder: _border(error ? AppColors.red700 : AppColors.ring, 2),
          border: _border(AppColors.input, 1),
        ),
      ),
    );
  }
}

/// 고칠 수 없는 값을 입력칸 모양으로 보인다 (회색 바탕). A6-2 고른 와이파이 이름.
class ReadOnlyField extends StatelessWidget {
  const ReadOnlyField(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: AppSize.input),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s12,
        vertical: AppSpace.s10,
      ),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: AppColors.muted,
        border: Border.all(color: AppColors.input),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Text(text, style: AppText.body15),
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
