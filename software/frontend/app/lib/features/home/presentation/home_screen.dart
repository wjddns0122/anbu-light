import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/layout.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';
import 'home_providers.dart';
import 'widgets/alert_home_view.dart';
import 'widgets/checking_home_view.dart';
import 'widgets/normal_home_view.dart';
import 'widgets/offline_home_view.dart';

/// 홈 탭 (F3). 가구 상태에 따라 B1 정상 / B2 확인 중 / B3 연결 끊김 / 알림·비상.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeStateProvider);
    return AppPage(
      body: AsyncBody(
        value: home,
        errorText: (e) => e is NoHouseholdException
            ? '연결된 가구가 없어요.\n기기를 등록하면 여기에 보여요.'
            : null,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HouseholdHeader(
              alias: state.alias,
              subtitle: state.deviceLabel,
              // 기기가 없거나 아직 받은 것이 없으면 "연결 끊김"이 아니다 (I3 10절 11번)
              status: state is OfflineHome && !state.everSeen
                  ? null
                  : state.status,
            ),
            Expanded(
              child: switch (state) {
                NormalHome() => NormalHomeView(state: state),
                CheckingHome() => CheckingHomeView(state: state),
                OfflineHome() => OfflineHomeView(state: state),
                AlertHome() => AlertHomeView(state: state),
              },
            ),
          ],
        ),
      ),
    );
  }
}
