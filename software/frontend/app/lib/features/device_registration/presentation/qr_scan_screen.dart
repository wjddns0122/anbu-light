import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/emergency_banner.dart';
import '../../../core/widgets/form_fields.dart';
import '../../../core/widgets/layout.dart';
import 'widgets/qr_viewfinder.dart';
import 'widgets/registration_header.dart';

/// A4 기기 등록 1/4 · QR (F10)
class QrScanScreen extends StatelessWidget {
  const QrScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void next() => context.push(Routes.registerInfo);

    return AppPage(
      header: const RegistrationHeader(step: 1),
      body: ScrollBody(
        padding: AppSpace.screenFlow,
        spacing: AppSpace.s14,
        children: [
          Text('기기 바닥의 QR 코드를\n비춰 주세요', style: AppText.title24),
          // mock: 카메라 칸을 누르면 인식된 것으로 보고 다음 단계로
          GestureDetector(onTap: next, child: const QrViewfinder()),
          HelpLine(
            text: 'QR 아래에 anbu-005 같은 기기 번호가 있어요',
            icon: AppIcons.info,
            iconSize: AppIconSize.md,
            style: AppText.body13.muted,
          ),
          const Spacer(),
          AppButton(
            label: '번호 직접 입력',
            icon: AppIcons.squarePen,
            variant: AppButtonVariant.outline,
            size: AppButtonSize.md,
            onPressed: next,
          ),
          const EmergencyBanner(),
        ],
      ),
    );
  }
}
