import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../data/life_settings_presenter.dart';

/// B13 홈 · 외출 중: 외출·부재가 끝나는 때와 "집에 오셨어요 · 부재 끝내기"
class AwayBanner extends StatelessWidget {
  const AwayBanner({
    super.key,
    required this.until,
    required this.onEnd,
    this.busy = false,
    this.checking = false,
    this.offline = false,
  });

  final DateTime until;
  final VoidCallback onEnd;

  /// 끝내는 중이면 버튼을 끈다
  final bool busy;

  /// 외출을 켜기 전에 시작한 본인 확인이 아직 도는 중인지. 기기는 그것을 끝까지 한다 (H14).
  final bool checking;

  /// 기기 연결이 끊겼는지. 비상 버튼을 눌러도 다시 연결될 때까지 알림이 오지 않는다.
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final blue = AppText.body13.withColor(AppColors.blue700);
    return Container(
      padding: const EdgeInsets.all(AppSpace.s14),
      decoration: BoxDecoration(
        color: AppColors.blue50,
        border: Border.all(color: AppColors.blue200),
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s12,
        children: [
          const AppIcon(
            AppIcons.logOut,
            size: AppIconSize.xl,
            color: AppColors.blue700,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpace.s4,
              children: [
                Text(
                  '외출 중 · ${awayUntilText(until)}',
                  style: AppText.body15.semibold.withColor(AppColors.blue700),
                ),
                Text(
                  checking
                      ? '이미 여쭤보기 시작한 확인은 끝까지 해요. 버튼을 누르지 않으시면 알림이 가요.'
                      : offline
                      ? '끊김 알림은 쉬어요. 연결이 끊긴 동안에는 비상 버튼을 눌러도 바로 알려 드리지 못해요.'
                      : '이 동안은 여쭤보지 않고 끊김 알림도 쉬어요. 비상 버튼은 그대로예요.',
                  style: blue,
                ),
                _EndButton(
                  onPressed: busy ? null : onEnd,
                  style: blue.semibold,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 흰 바탕 작은 버튼 (모양은 Figma대로, 누르는 곳은 48)
class _EndButton extends StatelessWidget {
  const _EndButton({required this.onPressed, required this.style});

  final VoidCallback? onPressed;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.md);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSize.minTap),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Material(
              color: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: const BorderSide(color: AppColors.blue200),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.s12,
                    vertical: AppSpace.s8,
                  ),
                  child: Text(
                    '집에 오셨어요 · 부재 끝내기',
                    style: onPressed == null
                        ? style.withColor(AppColors.mutedForeground)
                        : style,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
