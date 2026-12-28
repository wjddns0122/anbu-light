import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../domain/household_status.dart';
import '../router/routes.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'app_icon.dart';
import 'badges.dart';

/// 뒤로 가기 + 제목 18 Bold (+ 오른쪽 요소)
class BackTitleBar extends StatelessWidget {
  const BackTitleBar({
    super.key,
    required this.title,
    this.trailing,
    this.onBack,
  });

  final String title;
  final Widget? trailing;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    // 글자를 키워도 잘리지 않게 높이는 최소값만 둔다.
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSize.topBar),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.s10,
          AppSpace.s4,
          AppSpace.s20,
          AppSpace.s4,
        ),
        child: Row(
          spacing: AppSpace.s2,
          children: [
            IconButton(
              // 앞 화면이 없으면(go로 왔거나 바로 연 경우) 홈으로 간다.
              onPressed:
                  onBack ??
                  () => context.canPop()
                      ? context.pop()
                      : context.go(Routes.home),
              icon: const AppIcon(AppIcons.arrowLeft, size: AppIconSize.xxl),
              tooltip: '뒤로',
            ),
            Expanded(
              child: Text(
                title,
                style: AppText.title18,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// 탭 첫 화면 제목 22 Bold (+ 오른쪽 요소)
class TabTitleBar extends StatelessWidget {
  const TabTitleBar({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.s20,
        vertical: AppSpace.s10,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpace.s36),
        child: Row(
          children: [
            Expanded(child: Text(title, style: AppText.title22)),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// 홈 위쪽: 가구 별칭 22 Bold + 기기·보호자 + 상태 배지
class HouseholdHeader extends StatelessWidget {
  const HouseholdHeader({
    super.key,
    required this.alias,
    required this.subtitle,
    required this.status,
  });

  final String alias;
  final String subtitle;

  /// null이면 배지를 두지 않는다
  final HouseholdStatus? status;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        AppSpace.s10,
        AppSpace.s20,
        AppSpace.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.s2,
        children: [
          Row(
            spacing: AppSpace.s8,
            children: [
              Expanded(child: Text(alias, style: AppText.title22)),
              if (status case final s?) StatusBadge(s),
            ],
          ),
          // 안내가 길어질 수 있어 배지 아래에 전체 폭으로 둔다
          Text(subtitle, style: AppText.caption12.muted),
        ],
      ),
    );
  }
}

/// 기기 등록 단계 막대 (n칸 중 앞에서부터 채움)
class StepProgress extends StatelessWidget {
  const StepProgress({super.key, required this.total, required this.current});

  final int total;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.s20,
        0,
        AppSpace.s20,
        AppSpace.s4,
      ),
      child: Row(
        spacing: AppSpace.s6,
        children: [
          for (var i = 0; i < total; i++)
            Expanded(
              child: Container(
                height: AppSize.stepBar,
                decoration: BoxDecoration(
                  color: i < current ? AppColors.chart2 : AppColors.muted,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
