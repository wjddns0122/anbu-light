import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_actions.dart';
import 'app_button.dart';
import 'app_icon.dart';

/// Figma "배너/119" (F7 "위급하면 119"). 누르면 119 전화를 건다.
/// 위급할 때만 `EmergencyFooter`(layout.dart)가 화면 아래에 고정해 둔다 (알림 중인 홈·알림 상세).
class EmergencyBanner extends StatelessWidget {
  const EmergencyBanner({super.key, this.message = '응급 구조 서비스가 아닙니다.'});

  final String message;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return Semantics(
      button: true,
      label: '위급하면 119에 전화하기. $message',
      excludeSemantics: true,
      child: Material(
        color: AppColors.red50,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: AppColors.red200),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () => call119(context),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSize.minTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.s14,
                vertical: AppSpace.s10,
              ),
              child: Row(
                spacing: AppSpace.s8,
                children: [
                  const AppIcon(
                    AppIcons.phone,
                    size: AppIconSize.md,
                    color: AppColors.red600,
                  ),
                  // 글자를 크게 키워도 잘리지 않게 줄을 바꾼다.
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '위급하면 119  ',
                            style: AppText.body14.bold,
                          ),
                          TextSpan(text: message, style: AppText.body13),
                        ],
                      ),
                      style: AppText.body13.withColor(AppColors.red700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 비상(B6·B9)의 큰 "119에 전화하기"
class EmergencyCallButton extends StatelessWidget {
  const EmergencyCallButton({super.key});

  /// 글자가 아주 크면 요약 카드가 길어 버튼이 첫 화면 밖으로 밀리므로 카드보다 위에 둔다.
  static bool isFirst(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) > 16 * 1.5;

  @override
  Widget build(BuildContext context) => AppButton(
    label: '119에 전화하기',
    icon: AppIcons.phone,
    variant: AppButtonVariant.danger,
    size: AppButtonSize.xl,
    onPressed: () => call119(context),
  );
}
