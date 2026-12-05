import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/emergency_banner.dart';
import '../../../core/widgets/layout.dart';
import '../domain/alert_models.dart';
import 'alert_providers.dart';
import 'widgets/timeline.dart';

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
                  Expanded(child: _StatTile(stat: s)),
              ],
            ),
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
            AppButton(label: '홈으로', onPressed: () => context.go(Routes.home)),
            const EmergencyBanner(),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.stat});

  final ClosedStat stat;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s2,
        children: [
          Text(stat.label, style: AppText.caption11.muted),
          Text(stat.value, style: AppText.title18),
        ],
      ),
    );
  }
}
