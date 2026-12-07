import 'package:flutter/widgets.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_icon.dart';

/// A4 카메라 화면 자리. 실제 카메라는 이번 범위가 아니라 Figma 모양만 그린다.
class QrViewfinder extends StatelessWidget {
  const QrViewfinder({super.key});

  static const _frame = AppSize.qrFrame;
  static const _corner = 36.0;
  static const _stroke = 4.0;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 320 / 300,
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.zinc900,
          borderRadius: BorderRadius.circular(AppRadius.xxl),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // 기기 바닥과 QR 라벨
            Container(
              width: AppSize.qrDevice,
              height: AppSize.qrDevice,
              decoration: BoxDecoration(
                color: AppColors.zinc700,
                borderRadius: BorderRadius.circular(AppRadius.device),
              ),
              alignment: Alignment.center,
              child: Container(
                width: AppSize.qrLabel,
                height: AppSize.qrLabel,
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                alignment: Alignment.center,
                child: const AppIcon(
                  AppIcons.qrCode,
                  size: AppIconSize.scan,
                  color: AppColors.zinc900,
                ),
              ),
            ),
            // 맞춤 칸 네 모서리 + 스캔 선
            const SizedBox.square(
              dimension: _frame,
              child: Stack(
                children: [
                  _Corner(top: true, left: true),
                  _Corner(top: true, left: false),
                  _Corner(top: false, left: true),
                  _Corner(top: false, left: false),
                ],
              ),
            ),
            Container(
              width: _frame,
              height: AppSize.scanLine,
              color: AppColors.chart2,
            ),
            Positioned(
              bottom: AppSpace.s12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.s12,
                  vertical: AppSpace.s6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.black,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpace.s6,
                  children: [
                    const AppIcon(
                      AppIcons.camera,
                      size: AppIconSize.sm,
                      color: AppColors.white,
                    ),
                    Text(
                      '어두우면 화면을 눌러 플래시를 켜세요',
                      style: AppText.caption12.withColor(AppColors.white),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Corner extends StatelessWidget {
  const _Corner({required this.top, required this.left});

  final bool top;
  final bool left;

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: AppColors.chart2,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
    );
    return Positioned(
      top: top ? 0 : null,
      bottom: top ? null : 0,
      left: left ? 0 : null,
      right: left ? null : 0,
      child: SizedBox.square(
        dimension: QrViewfinder._corner,
        child: Stack(
          children: [
            Positioned(
              top: top ? 0 : null,
              bottom: top ? null : 0,
              left: 0,
              right: 0,
              child: bar(QrViewfinder._corner, QrViewfinder._stroke),
            ),
            Positioned(
              left: left ? 0 : null,
              right: left ? null : 0,
              top: 0,
              bottom: 0,
              child: bar(QrViewfinder._stroke, QrViewfinder._corner),
            ),
          ],
        ),
      ),
    );
  }
}
