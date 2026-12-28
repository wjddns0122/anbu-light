import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/routes.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/emergency_banner.dart';
import '../../../core/widgets/layout.dart';
import '../domain/alert_models.dart';
import 'alert_providers.dart';
import 'widgets/alert_actions.dart';
import 'widgets/choose_answer_sheet.dart';
import 'widgets/emergency_detail.dart';
import 'widgets/info_detail.dart';
import 'widgets/no_response_detail.dart';

/// 알림 상세 (F4). B5 대답 없음 / B6 비상 버튼 / 온도·연결 끊김.
class AlertDetailScreen extends ConsumerStatefulWidget {
  const AlertDetailScreen({
    super.key,
    required this.alertId,
    this.onTop = false,
  });

  final String alertId;

  /// 녹음·기기 등록처럼 하단 탭 없는 화면 위에 열렸는지. 닫은 뒤 보던 화면으로 돌아간다.
  final bool onTop;

  @override
  ConsumerState<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends ConsumerState<AlertDetailScreen> {
  /// 처리 요청 중에는 버튼을 다시 눌러도 무시한다.
  bool _busy = false;
  Future<void>? _inFlight;

  /// 요청을 보냈으면 true, 다른 요청 중이라 보내지 않았으면 false.
  Future<bool> _run(Future<void> Function(AlertActions a) action) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      final request = action(ref.read(alertActionsProvider));
      _inFlight = request;
      await request;
      return true;
    } catch (e) {
      if (mounted) {
        final alert = ref.read(alertDetailProvider(widget.alertId)).value;
        showAppMessage(
          context,
          actionErrorText(e),
          // 맨 위에 있는 119 버튼을 가리지 않게 한다
          atBottom:
              alert is EmergencyAlert && EmergencyCallButton.isFirst(context),
        );
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final reason = await showChooseAnswerSheet(context);
    if (reason == null || !mounted) return;
    // 확인 요청이 아직 가는 중이면 끝나기를 기다렸다가 닫는다 (고른 답을 버리지 않는다)
    try {
      await _inFlight;
    } catch (_) {
      // 확인이 실패한 안내는 _run이 이미 보였다
    }
    if (!mounted) return;
    final bool sent;
    try {
      sent = await _run((a) => a.close(widget.alertId, reason));
    } catch (_) {
      return; // 닫지 못했으면 상세에 남는다
    }
    // 닫기를 보내지 않았으면 완료 화면으로 가지 않는다
    if (!sent || !mounted) return;
    if (!widget.onTop || !context.canPop()) {
      return context.go(Routes.alertClosed(widget.alertId));
    }
    // 그 사이 위에 다른 알림이 열렸으면 그것을 닫지 않는다
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    // 아래에 둔 녹음이나 등록이 사라지지 않게 완료 화면 대신 돌아간다
    showAppMessage(context, '알림을 닫았어요.');
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.alertId;
    final detail = ref.watch(alertDetailProvider(id));
    final handlers = AlertHandlers(
      onAcknowledge: () => _run((a) => a.acknowledge(id)).ignore(),
      onRequestVisit: () => _run((a) => a.requestVisit(id)).ignore(),
      onClose: _close,
    );
    // 불러오기 전에는 비상인지 모르므로 배지를 두지 않는다.
    final status = switch (detail.value) {
      EmergencyAlert() => HouseholdStatus.emergency,
      NoResponseAlert() || InfoAlert() => HouseholdStatus.alert,
      null => null,
    };
    return AppPage(
      // 진행 중인 알림만 119 띠를 둔다 (F7). 비상(B6)은 큰 119 버튼이 먼저 있다.
      // 아직 읽지 못했으면 비상일 수 있으므로 띠를 보인다 (인터넷이 끊겨도 전화는 될 수 있다).
      emergencyBanner: switch (detail.value) {
        null => true,
        EmergencyAlert() => false,
        final a => a.state != AlertState.closed,
      },
      header: BackTitleBar(
        title: '알림',
        trailing: status == null ? null : StatusBadge(status),
      ),
      body: AsyncBody(
        value: detail,
        builder: (alert) => switch (alert) {
          NoResponseAlert() => NoResponseDetailView(
            alert: alert,
            handlers: handlers,
          ),
          EmergencyAlert() => EmergencyDetailView(
            alert: alert,
            handlers: handlers,
          ),
          InfoAlert() => InfoDetailView(
            alert: alert,
            icon: alert.kind == InfoKind.offline
                ? AppIcons.wifiOff
                : AppIcons.thermometer,
            handlers: handlers,
          ),
        },
      ),
    );
  }
}
