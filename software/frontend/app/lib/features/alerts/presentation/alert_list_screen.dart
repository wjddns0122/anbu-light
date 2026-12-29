import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_shell.dart';
import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/charts/app_bar_chart.dart';
import '../../../core/widgets/layout.dart';
import '../../../core/widgets/segmented_tabs.dart';
import '../../calls/presentation/call_elder.dart';
import '../domain/alert_models.dart';
import 'alert_providers.dart';
import 'widgets/alert_actions.dart';
import 'widgets/choose_answer_sheet.dart';

/// C1 알림 목록 (알림 탭 첫 화면)
class AlertListScreen extends ConsumerStatefulWidget {
  const AlertListScreen({super.key});

  @override
  ConsumerState<AlertListScreen> createState() => _AlertListScreenState();
}

class _AlertListScreenState extends ConsumerState<AlertListScreen> {
  /// 0 진행 중 · 1 지난 알림 · 2 전체
  int _segment = 0;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(alertListProvider);
    return AppPage(
      header: TabTitleBar(
        title: '알림',
        trailing: IconButton(
          onPressed: () => openInSettings(context, Routes.settings),
          tooltip: '알림 설정',
          icon: const AppIcon(
            AppIcons.settings,
            size: AppIconSize.lg,
            color: AppColors.mutedForeground,
          ),
        ),
      ),
      body: AsyncBody(
        value: list,
        builder: (data) => ScrollBody(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            0,
            AppSpace.s16,
            AppSpace.s12,
          ),
          spacing: AppSpace.s10,
          children: [
            SegmentedTabs(
              labels: ['진행 중 ${data.ongoing.length}', '지난 알림', '전체'],
              selectedIndex: _segment,
              expand: true,
              onChanged: (i) => setState(() => _segment = i),
            ),
            _ResponseCard(data: data),
            if (_segment != 1) ...[
              const SectionLabel('진행 중'),
              if (data.ongoing.isEmpty)
                const _EmptyNote('지금 진행 중인 알림이 없어요')
              else
                for (final a in data.ongoing) _OngoingCard(alert: a),
            ],
            if (_segment != 0) ...[
              const SectionLabel('지난 알림'),
              if (data.past.isEmpty)
                const _EmptyNote('지난 30일 동안 닫은 알림이 없어요')
              else
                DividedCard(
                  children: [for (final p in data.past) _PastRow(alert: p)],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return AppCard(child: Text(text, style: AppText.body14.muted));
  }
}

class _ResponseCard extends StatelessWidget {
  const _ResponseCard({required this.data});

  final AlertList data;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        spacing: AppSpace.s10,
        children: [
          CardHeader(
            title: '최근 30일',
            subtitle: '보호자 확인까지 걸린 시간',
            large: true,
            trailing: Text(
              data.responseAverage,
              style: AppText.body13.semibold,
            ),
          ),
          // 디자인은 알림이 있던 날만 같은 높이로 표시한다.
          AppBarChart(
            values: [for (final v in data.responseBars) v == null ? null : 1],
            height: AppChart.h40,
            barWidth: AppChart.barThin,
            maxValue: 1,
            colorAt: (i) => i >= 28 ? AppColors.amber500 : AppColors.chart2,
          ),
        ],
      ),
    );
  }
}

class _OngoingCard extends ConsumerWidget {
  const _OngoingCard({required this.alert});

  final OngoingAlert alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 글자를 크게 키우면 배지·별칭·시각이 한 줄에 들어가지 않아 별칭을 아래 줄에 둔다
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final alias = Text(alert.alias, style: AppText.body15.semibold);
    // 진행 중 알림은 상태 배지와 같은 빨강 (README 디자인 규칙: 빨강 알림·비상)
    return AppCard(
      color: AppColors.red50,
      borderColor: AppColors.red200,
      padding: const EdgeInsets.all(AppSpace.s14),
      onTap: () => context.go(Routes.alertDetail(alert.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s8,
        children: [
          Row(
            spacing: AppSpace.s8,
            children: [
              StatusBadge(alert.status),
              Expanded(
                child: large
                    ? Text(
                        alert.time,
                        style: AppText.caption12.muted,
                        textAlign: TextAlign.end,
                      )
                    : alias,
              ),
              if (!large)
                TrailingTime(alert.time, style: AppText.caption12.muted),
            ],
          ),
          if (large) alias,
          Text(
            alert.statusText,
            style: AppText.body14.withColor(AppColors.red700),
          ),
          Row(
            spacing: AppSpace.s6,
            children: [
              Expanded(
                child: AppButton(
                  label: '답 고르고 닫기',
                  size: AppButtonSize.xs,
                  onPressed: () async {
                    final reason = await showChooseAnswerSheet(context);
                    if (reason == null || !context.mounted) return;
                    try {
                      await ref
                          .read(alertActionsProvider)
                          .close(alert.id, reason);
                    } catch (e) {
                      if (context.mounted) {
                        showAppMessage(context, actionErrorText(e));
                      }
                      return;
                    }
                    if (context.mounted) {
                      context.go(Routes.alertClosed(alert.id));
                    }
                  },
                ),
              ),
              Expanded(
                child: AppButton(
                  label: '전화',
                  icon: AppIcons.phone,
                  variant: AppButtonVariant.outline,
                  size: AppButtonSize.xs,
                  onPressed: () => callElder(
                    context,
                    householdId: alert.householdId,
                    alias: alert.alias,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PastRow extends StatelessWidget {
  const _PastRow({required this.alert});

  final PastAlert alert;

  @override
  Widget build(BuildContext context) {
    final resolved = alert.reason != CloseReason.deviceIssue;
    return InkWell(
      onTap: () => context.go(Routes.alertClosed(alert.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.s14,
          vertical: AppSpace.s12,
        ),
        child: Row(
          spacing: AppSpace.s12,
          children: [
            IconCircle(
              size: AppSize.circle30,
              color: resolved ? AppColors.green50 : AppColors.zinc50,
              child: AppIcon(
                resolved ? AppIcons.circleCheck : AppIcons.wifiOff,
                size: AppIconSize.compact,
                color: resolved ? AppColors.green700 : AppColors.zinc700,
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpace.s2,
                children: [
                  Text(alert.title, style: AppText.body14.semibold),
                  Text(alert.subtitle, style: AppText.caption12.muted),
                ],
              ),
            ),
            const AppIcon(
              AppIcons.chevronRight,
              size: AppIconSize.md,
              color: AppColors.mutedForeground,
            ),
          ],
        ),
      ),
    );
  }
}
