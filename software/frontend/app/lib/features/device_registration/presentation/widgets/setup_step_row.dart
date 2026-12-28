import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';

/// A6 설치 순서 한 줄. 앱은 기기가 어느 단계인지 모르므로 번호만 보인다.
class SetupStepRow extends StatelessWidget {
  const SetupStepRow({
    super.key,
    required this.number,
    required this.title,
    required this.detail,
  });

  final int number;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s10,
      ),
      child: Row(
        spacing: AppSpace.s12,
        children: [
          Container(
            width: AppSize.iconBox,
            height: AppSize.iconBox,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$number',
                style: AppText.caption12.bold.withColor(
                  AppColors.primaryForeground,
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s1,
              children: [
                Text(title, style: AppText.body14.semibold),
                Text(detail, style: AppText.caption12.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
