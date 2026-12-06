import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/charts/ring_chart.dart';
import '../../../core/widgets/layout.dart';
import '../domain/registration_models.dart';
import 'registration_providers.dart';

/// A8 등록 완료
class RegistrationDoneScreen extends ConsumerWidget {
  const RegistrationDoneScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      bannerSide: AppSpace.s20,
      body: AsyncBody(
        value: ref.watch(registrationInfoProvider),
        builder: (info) => ScrollBody(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s20,
            AppSpace.s28,
            AppSpace.s20,
            AppSpace.s16,
          ),
          spacing: AppSpace.s14,
          children: [
            Center(
              child: RingChart.progress(
                size: AppChart.ring88,
                fraction: 1,
                color: AppColors.chart2,
                thicknessRatio: 0.12,
                center: const AppIcon(
                  AppIcons.check,
                  size: AppIconSize.jumbo,
                  color: AppColors.chart2,
                ),
              ),
            ),
            Column(
              spacing: AppSpace.s4,
              children: [
                Text(
                  '${info.defaultAlias} 등록을 마쳤어요',
                  style: AppText.title24,
                  textAlign: TextAlign.center,
                ),
                Text(
                  '이제 앱을 닫아도 알림은 와요.',
                  style: AppText.body14.muted,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
            DividedCard(
              children: [
                for (final item in info.completion) _CompletionRow(item: item),
              ],
            ),
            _WatchFlowCard(steps: info.watchSteps),
            const Spacer(),
            AppButton(label: '홈으로', onPressed: () => context.go(Routes.home)),
          ],
        ),
      ),
    );
  }
}

class _CompletionRow extends StatelessWidget {
  const _CompletionRow({required this.item});

  final CompletionItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s14,
        vertical: AppSpace.s12,
      ),
      child: Row(
        spacing: AppSpace.s10,
        children: [
          const IconCircle(
            size: AppSize.circle22,
            color: AppColors.green100,
            child: AppIcon(
              AppIcons.check,
              size: AppIconSize.xxs,
              color: AppColors.green700,
            ),
          ),
          Expanded(child: Text(item.label, style: AppText.body14.medium)),
          Flexible(
            child: Text(
              item.value,
              style: AppText.body13.medium.muted,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

class _WatchFlowCard extends StatelessWidget {
  const _WatchFlowCard({required this.steps});

  final List<WatchStep> steps;

  static (AppIcons, Color) _look(WatchStepKind k) => switch (k) {
    WatchStepKind.motion => (AppIcons.activity, AppColors.chart2),
    WatchStepKind.voice => (AppIcons.mic, AppColors.blue600),
    WatchStepKind.guardian => (AppIcons.bell, AppColors.amber600),
    WatchStepKind.agency => (AppIcons.users, AppColors.red600),
  };

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < steps.length; i++) {
      final (icon, color) = _look(steps[i].kind);
      if (i > 0) {
        children.add(
          const Padding(
            padding: EdgeInsets.only(top: AppSpace.s10),
            child: AppIcon(
              AppIcons.chevronRight,
              size: AppIconSize.sm,
              color: AppColors.mutedForeground,
            ),
          ),
        );
      }
      children.add(
        Expanded(
          child: Column(
            spacing: AppSpace.s6,
            children: [
              IconCircle(
                size: AppSize.circle36,
                child: AppIcon(icon, size: AppIconSize.lg, color: color),
              ),
              Text(
                steps[i].label,
                style: AppText.caption11.muted,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.s14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: [
              Text('이렇게 지켜봐요', style: AppText.body15.semibold),
              Text('움직임이 없을 때 알림이 가는 순서', style: AppText.caption12.muted),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.s2,
            children: children,
          ),
          Text('시간 기준은 시범 운영 뒤 바뀔 수 있어요', style: AppText.caption11.muted),
        ],
      ),
    );
  }
}
