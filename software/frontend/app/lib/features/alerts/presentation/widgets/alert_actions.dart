import 'package:flutter/material.dart';

import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../domain/alert_models.dart';

/// 알림 상세(B5·B6)의 처리 버튼 묶음 (PRD F4).
/// 확인함·방문 요청은 알림을 닫지 않고, 닫을 때는 답(종료 사유)을 고른다.
class AlertHandlers {
  const AlertHandlers({
    required this.onAcknowledge,
    required this.onRequestVisit,
    required this.onClose,
  });

  final VoidCallback onAcknowledge;
  final VoidCallback onRequestVisit;
  final VoidCallback onClose;
}

/// "확인했어요" 버튼. 이미 확인했으면 꺼진 "확인함"으로 보인다.
class AcknowledgeButton extends StatelessWidget {
  const AcknowledgeButton({
    super.key,
    required this.state,
    required this.onPressed,
    this.size = AppButtonSize.sm,
  });

  final AlertState state;
  final VoidCallback onPressed;
  final AppButtonSize size;

  @override
  Widget build(BuildContext context) {
    final done = state != AlertState.open;
    return AppButton(
      label: done ? '확인함' : '확인했어요',
      icon: AppIcons.check,
      size: size,
      onPressed: done ? null : onPressed,
    );
  }
}

/// 방문 요청 · 답 고르고 닫기 글자 버튼
class AlertMoreActions extends StatelessWidget {
  const AlertMoreActions({
    super.key,
    required this.state,
    required this.handlers,
  });

  final AlertState state;
  final AlertHandlers handlers;

  @override
  Widget build(BuildContext context) {
    final visitRequested = state == AlertState.visitRequested;
    return Column(
      children: [
        TextAction(
          label: visitRequested ? '기관에 방문을 요청했어요' : '기관 담당자에게 방문 요청',
          style: AppText.body14.medium,
          trailingIcon: visitRequested ? AppIcons.check : AppIcons.chevronRight,
          onPressed: visitRequested ? null : handlers.onRequestVisit,
        ),
        TextAction(
          label: '외출·병원 등 답 고르고 알림 닫기',
          style: AppText.body14.medium,
          trailingIcon: AppIcons.chevronRight,
          onPressed: handlers.onClose,
        ),
      ],
    );
  }
}
