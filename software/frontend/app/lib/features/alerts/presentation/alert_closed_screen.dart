import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/app_shell.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import 'alert_providers.dart';
import 'widgets/timeline.dart';
import 'widgets/visit_result_card.dart';

/// B8 처리 완료 (F4)
class AlertClosedScreen extends ConsumerWidget {
  const AlertClosedScreen({super.key, required this.alertId});

  final String alertId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      header: BackTitleBar(
        title: '알림',
        trailing: const StatusBadge(HouseholdStatus.normal),
      ),
      body: AsyncBody(
        value: ref.watch(closedAlertProvider(alertId)),
        builder: (closed) => ScrollBody(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s8,
            AppSpace.s16,
            AppSpace.s12,
          ),
          spacing: AppSpace.s10,
          children: [
            Column(
              spacing: AppSpace.s6,
              children: [
                const IconCircle(
                  size: AppSize.circle52,
                  color: AppColors.green50,
                  borderColor: AppColors.green200,
                  child: AppIcon(
                    AppIcons.circleCheck,
                    size: AppIconSize.hero,
                    color: AppColors.green700,
                  ),
                ),
                Text('알림을 닫았어요', style: AppText.title22),
                Text(closed.summary, style: AppText.body14.muted),
              ],
            ),
            Row(
              spacing: AppSpace.s8,
              children: [
                for (final s in closed.stats)
                  Expanded(
                    child: StatTile(label: s.label, value: s.value),
                  ),
              ],
            ),
            if (closed.visit case final v?) VisitResultCard(visit: v),
            AppCard(
              child: Column(
                spacing: AppSpace.s8,
                children: [
                  CardHeader(
                    title: '처리 기록',
                    subtitle: closed.date,
                    large: true,
                  ),
                  for (final e in closed.log) TimelineRow(entry: e),
                ],
              ),
            ),
            const Spacer(),
            AppButton(label: '홈으로', onPressed: () => _goHome(context)),
          ],
        ),
      ),
    );
  }
}

/// 홈 탭으로 간다. 알림 탭은 다음에 누를 때 목록부터 보인다.
/// (그냥 홈으로 가면 알림 탭이 이 화면을 기억해서 또 보인다.)
void _goHome(BuildContext context) {
  if (StatefulNavigationShell.maybeOf(context) == null) {
    context.go(Routes.home);
  } else {
    AppShell.leaveAndReset(context, 0);
  }
}
