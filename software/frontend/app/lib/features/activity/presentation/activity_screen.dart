import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/layout.dart';
import '../../../core/widgets/segmented_tabs.dart';
import '../../home/domain/home_repository.dart';
import 'activity_providers.dart';
import 'widgets/today_activity_view.dart';
import 'widgets/week_activity_view.dart';

/// 활동 탭 (F8). C2 오늘 / C3 7일.
class ActivityScreen extends ConsumerStatefulWidget {
  const ActivityScreen({super.key});

  @override
  ConsumerState<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends ConsumerState<ActivityScreen> {
  int _period = 0;

  /// 홈과 같이, 연결된 가구가 없으면 등록하라고 안내한다
  String? _errorText(Object e) =>
      e is NoHouseholdException ? '연결된 가구가 없어요.\n기기를 등록하면 여기에 보여요.' : null;

  Widget? _errorAction(Object e) => e is NoHouseholdException
      ? AppButton(
          label: '기기 등록하기',
          expand: false,
          onPressed: () => context.push(Routes.registerQr),
        )
      : null;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      header: TabTitleBar(
        title: '최근 활동',
        trailing: SegmentedTabs(
          labels: const ['오늘', '7일'],
          selectedIndex: _period,
          onChanged: (i) => setState(() => _period = i),
        ),
      ),
      body: _period == 0
          ? AsyncBody(
              value: ref.watch(todayActivityProvider),
              errorText: _errorText,
              errorAction: _errorAction,
              builder: (d) => TodayActivityView(data: d),
            )
          : AsyncBody(
              value: ref.watch(weekActivityProvider),
              errorText: _errorText,
              errorAction: _errorAction,
              builder: (d) => WeekActivityView(data: d),
            ),
    );
  }
}
