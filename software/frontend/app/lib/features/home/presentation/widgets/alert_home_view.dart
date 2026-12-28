import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/alert_notice_card.dart';
import '../../../../core/widgets/app_actions.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/emergency_banner.dart';
import '../../../../core/widgets/layout.dart';
import '../../../alerts/domain/alert_models.dart';
import '../../../alerts/presentation/alert_providers.dart';
import '../../../alerts/presentation/widgets/alert_actions.dart';
import '../../../calls/presentation/call_elder.dart';
import '../../domain/home_state.dart';

/// 홈 · 알림/비상 진행 중 (F3 "알림 → 알림으로 이동").
/// 비상은 B9: 119 전화가 첫 버튼이고, 어르신께 전화·확인했어요를 바로 누른다.
/// 대답 없음·온도·끊김 알림은 요약과 상세로 가기, 아래에 "위급하면 119"를 고정한다 (F7).
class AlertHomeView extends ConsumerStatefulWidget {
  const AlertHomeView({super.key, required this.state, this.header});

  final AlertHome state;
  final Widget? header;

  @override
  ConsumerState<AlertHomeView> createState() => _AlertHomeViewState();
}

class _AlertHomeViewState extends ConsumerState<AlertHomeView> {
  /// 확인 요청 중에는 다시 눌러도 보내지 않는다
  bool _busy = false;

  Future<void> _acknowledge() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // 홈·알림 목록·상세를 다시 읽는다 (AlertActions)
      await ref.read(alertActionsProvider).acknowledge(widget.state.alertId);
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          actionErrorText(e),
          // 맨 위에 있는 119 버튼을 가리지 않게 한다
          atBottom:
              widget.state.emergency && EmergencyCallButton.isFirst(context),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final emergency = state.emergency;
    final callFirst = EmergencyCallButton.isFirst(context);
    void openAlert() => context.go(Routes.alertDetail(state.alertId));
    final progress = Text(
      state.progressText,
      style: AppText.body14.medium.withColor(AppColors.red700),
    );

    return EmergencyFooter(
      show: !emergency,
      child: ScrollBody(
        header: widget.header,
        spacing: AppSpace.s10,
        children: [
          if (emergency && callFirst) const EmergencyCallButton(),
          AlertNoticeCard(
            icon: emergency ? AppIcons.siren : AppIcons.triangleAlert,
            title: state.title,
            time: state.time,
            description: state.description,
            strong: emergency,
          ),
          if (emergency) ...[
            if (!callFirst) const EmergencyCallButton(),
            Row(
              spacing: AppSpace.s8,
              children: [
                Expanded(
                  child: AppButton(
                    label: '어르신께 전화',
                    icon: AppIcons.phone,
                    variant: AppButtonVariant.outline,
                    size: AppButtonSize.md,
                    onPressed: () => callElder(
                      context,
                      householdId: state.householdId,
                      alias: state.alias,
                    ),
                  ),
                ),
                Expanded(
                  child: AcknowledgeButton(
                    // 알림 id를 모르면 보낼 곳이 없어 꺼 둔다
                    state: state.acknowledged || state.alertId.isEmpty
                        ? AlertState.acknowledged
                        : AlertState.open,
                    size: AppButtonSize.md,
                    onPressed: _acknowledge,
                  ),
                ),
              ],
            ),
            progress,
            AppButton(
              label: '알림 열고 처리하기',
              icon: AppIcons.chevronRight,
              variant: AppButtonVariant.outline,
              size: AppButtonSize.md,
              onPressed: openAlert,
            ),
          ] else ...[
            progress,
            AppButton(
              label: '알림 열고 처리하기',
              icon: AppIcons.chevronRight,
              onPressed: openAlert,
            ),
          ],
        ],
      ),
    );
  }
}
