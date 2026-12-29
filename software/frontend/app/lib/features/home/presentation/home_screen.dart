import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/layout.dart';
import '../../life_settings/presentation/life_settings_providers.dart';
import '../../life_settings/presentation/widgets/away_banner.dart';
import '../domain/home_repository.dart';
import '../domain/home_state.dart';
import 'home_providers.dart';
import 'widgets/alert_home_view.dart';
import 'widgets/checking_home_view.dart';
import 'widgets/normal_home_view.dart';
import 'widgets/offline_home_view.dart';

/// 홈 탭 (F3). 가구 상태에 따라 B1 정상 / B2 확인 중 / B3 연결 끊김 / 알림·비상.
/// 외출·부재 중이면 가구 이름 아래에 B13 "외출 중" 줄을 둔다 (F14).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeStateProvider);
    return AppPage(
      // 읽지 못해 받아 둔 화면도 없으면 비상인지 모르므로 119 띠를 보인다 (알림 상세와 같게)
      emergencyBanner:
          home.hasError &&
          !home.hasValue &&
          home.error is! NoHouseholdException,
      body: AsyncBody(
        value: home,
        errorText: (e) => e is NoHouseholdException
            ? '연결된 가구가 없어요.\n기기를 등록하면 여기에 보여요.'
            : null,
        errorAction: (e) => e is NoHouseholdException
            ? AppButton(
                label: '기기 등록하기',
                expand: false,
                onPressed: () => context.push(Routes.registerQr),
              )
            : null,
        builder: (state) {
          final household = HouseholdHeader(
            alias: state.alias,
            subtitle: state.deviceLabel,
            // 기기가 없거나 아직 받은 것이 없으면 "연결 끊김"이 아니다 (I3 10절 11번)
            status: state is OfflineHome && !state.everSeen
                ? null
                : state.status,
          );
          // 알림·비상 중에는 처리할 일이 먼저라 외출 줄을 두지 않는다
          final header = state is AlertHome
              ? household
              : _AwayHeader(
                  householdId: state.householdId,
                  header: household,
                  checking: state is CheckingHome,
                  offline: state is OfflineHome,
                );
          return switch (state) {
            NormalHome() => NormalHomeView(state: state, header: header),
            CheckingHome() => CheckingHomeView(state: state, header: header),
            OfflineHome() => OfflineHomeView(state: state, header: header),
            AlertHome() => AlertHomeView(state: state, header: header),
          };
        },
      ),
    );
  }
}

/// 가구 이름 + 외출 중이면 B13 줄. 생활 시간을 읽지 못하면 이름만 보인다.
class _AwayHeader extends ConsumerStatefulWidget {
  const _AwayHeader({
    required this.householdId,
    required this.header,
    required this.checking,
    required this.offline,
  });

  final String householdId;
  final Widget header;
  final bool checking;
  final bool offline;

  @override
  ConsumerState<_AwayHeader> createState() => _AwayHeaderState();
}

class _AwayHeaderState extends ConsumerState<_AwayHeader> {
  bool _busy = false;

  Future<void> _end() async {
    setState(() => _busy = true);
    try {
      await ref.read(lifeSettingsActionsProvider).endAway(widget.householdId);
      if (mounted) {
        showAppMessage(context, '부재를 끝냈어요. 기기는 다음 소식을 보낼 때부터 다시 살펴요.');
      }
    } catch (e) {
      if (mounted) showAppMessage(context, lifeSettingsErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(lifeSettingsProvider(widget.householdId)).value;
    final until = s?.awayUntil;
    if (s == null || until == null || !s.isAway(DateTime.now())) {
      return widget.header;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        // 본문 위 여백(4)과 합쳐 다음 카드와 10을 띄운다
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s4,
            AppSpace.s16,
            AppSpace.s6,
          ),
          child: AwayBanner(
            until: until,
            busy: _busy,
            onEnd: _end,
            checking: widget.checking,
            offline: widget.offline,
          ),
        ),
      ],
    );
  }
}
