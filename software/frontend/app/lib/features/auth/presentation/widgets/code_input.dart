import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_icon.dart';

/// 6자리 코드 칸. 지금 입력할 칸은 굵은 테두리와 커서.
class CodeBoxes extends StatelessWidget {
  const CodeBoxes({super.key, required this.code, this.length = 6});

  final String code;
  final int length;

  @override
  Widget build(BuildContext context) {
    return Row(
      spacing: AppSpace.s8,
      children: [
        for (var i = 0; i < length; i++)
          Expanded(
            child: _Box(
              digit: i < code.length ? code[i] : null,
              active: i == code.length,
            ),
          ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.digit, required this.active});

  final String? digit;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: AppSize.codeCell,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: active ? AppColors.ring : AppColors.input,
          width: active ? 2 : 1,
        ),
      ),
      child: digit != null
          ? Text(digit!, style: AppText.title24)
          : active
          ? Container(
              width: AppSize.caretWidth,
              height: AppSize.caretHeight,
              color: AppColors.foreground,
            )
          : null,
    );
  }
}

/// 앱 안 숫자 키패드 (A2). 빈칸 / 0 / 지우기
class NumberKeypad extends StatelessWidget {
  const NumberKeypad({
    super.key,
    required this.onDigit,
    required this.onDelete,
  });

  final ValueChanged<String> onDigit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', '<'],
    ];
    return Container(
      padding: const EdgeInsets.all(AppSpace.s6),
      decoration: BoxDecoration(
        color: AppColors.muted,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        spacing: AppSpace.s6,
        children: [
          for (final row in rows)
            Row(
              spacing: AppSpace.s6,
              children: [
                for (final key in row)
                  Expanded(
                    child: key.isEmpty
                        ? const SizedBox(height: AppSize.keypadKey)
                        : _Key(
                            label: key,
                            onTap: key == '<' ? onDelete : () => onDigit(key),
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: SizedBox(
          height: AppSize.keypadKey,
          child: Center(
            child: label == '<'
                ? Semantics(
                    button: true,
                    label: '한 자리 지우기',
                    child: const AppIcon(
                      AppIcons.arrowLeft,
                      size: AppIconSize.xl,
                    ),
                  )
                : Text(label, style: AppText.title20.medium),
          ),
        ),
      ),
    );
  }
}
