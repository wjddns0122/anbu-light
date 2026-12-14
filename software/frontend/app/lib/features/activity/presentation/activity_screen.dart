import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/layout.dart';
import '../../../core/widgets/segmented_tabs.dart';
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
              builder: (d) => TodayActivityView(data: d),
            )
          : AsyncBody(
              value: ref.watch(weekActivityProvider),
              builder: (d) => WeekActivityView(data: d),
            ),
    );
  }
}
