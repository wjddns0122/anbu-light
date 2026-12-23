import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/alert_notice_card.dart';
import '../../../../core/widgets/app_actions.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/layout.dart';
import '../../domain/home_state.dart';

/// 홈 · 알림/비상 진행 중 (F3 "알림 → 알림으로 이동").
/// Figma에 따로 없어서 알림 상세(B5·B6)의 요약 카드를 다시 쓴다.
class AlertHomeView extends StatelessWidget {
  const AlertHomeView({super.key, required this.state, this.header});

  final AlertHome state;
  final Widget? header;

  @override
  Widget build(BuildContext context) {
    return ScrollBody(
      header: header,
      spacing: AppSpace.s12,
      children: [
        AlertNoticeCard(
          icon: state.emergency ? AppIcons.siren : AppIcons.triangleAlert,
          title: state.title,
          time: state.time,
          description: state.description,
          strong: state.emergency,
        ),
        Text(
          state.progressText,
          style: AppText.body14.medium.withColor(AppColors.red700),
        ),
        if (state.emergency)
          AppButton(
            label: '119에 전화하기',
            icon: AppIcons.phone,
            variant: AppButtonVariant.danger,
            size: AppButtonSize.xl,
            onPressed: () => call119(context),
          ),
        AppButton(
          label: '알림 열고 처리하기',
          icon: AppIcons.chevronRight,
          variant: state.emergency
              ? AppButtonVariant.outline
              : AppButtonVariant.primary,
          onPressed: () => context.go(Routes.alertDetail(state.alertId)),
        ),
      ],
    );
  }
}
