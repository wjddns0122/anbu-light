import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/routes.dart';
import '../../../core/widgets/app_actions.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';
import 'alert_providers.dart';
import 'widgets/alert_actions.dart';
import 'widgets/choose_answer_sheet.dart';
import 'widgets/emergency_detail.dart';
import 'widgets/info_detail.dart';
import 'widgets/no_response_detail.dart';

/// 알림 상세 (F4). B5 대답 없음 / B6 비상 버튼 / 온도·연결 끊김.
class AlertDetailScreen extends ConsumerStatefulWidget {
  const AlertDetailScreen({super.key, required this.alertId});

  final String alertId;

  @override
  ConsumerState<AlertDetailScreen> createState() => _AlertDetailScreenState();
}

class _AlertDetailScreenState extends ConsumerState<AlertDetailScreen> {
  /// 처리 요청 중에는 버튼을 다시 눌러도 무시한다.
  bool _busy = false;

  Future<void> _run(Future<void> Function(AlertActions a) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(ref.read(alertActionsProvider));
    } catch (e) {
      if (mounted) {
        showAppMessage(
          context,
          e is AlertActionException
              ? e.message
              : '처리하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.',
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
    try {
      await _run((a) => a.close(widget.alertId, reason));
    } catch (_) {
      return; // 닫지 못했으면 상세에 남는다
    }
    if (mounted) context.go(Routes.alertClosed(widget.alertId));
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
