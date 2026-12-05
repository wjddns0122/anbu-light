import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/domain/household_status.dart';
import '../../../core/router/routes.dart';
import '../../../core/widgets/app_bars.dart';
import '../../../core/widgets/badges.dart';
import '../../../core/widgets/layout.dart';
import '../domain/alert_models.dart';
import 'alert_providers.dart';
import 'widgets/choose_answer_sheet.dart';
import 'widgets/emergency_detail.dart';
import 'widgets/no_response_detail.dart';

/// 알림 상세 (F4). B5 대답 없음 / B6 비상 버튼.
class AlertDetailScreen extends ConsumerWidget {
  const AlertDetailScreen({super.key, required this.alertId});

  final String alertId;

  Future<void> _close(
    BuildContext context,
    WidgetRef ref,
    CloseReason reason,
  ) async {
    await ref.read(alertRepositoryProvider).close(alertId, reason);
    if (context.mounted) context.go(Routes.alertClosed(alertId));
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final reason = await showChooseAnswerSheet(context);
    if (reason != null && context.mounted) await _close(context, ref, reason);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(alertDetailProvider(alertId));
    final status = switch (detail.value) {
      EmergencyAlert() => HouseholdStatus.emergency,
      _ => HouseholdStatus.alert,
    };
    return AppPage(
      header: BackTitleBar(title: '알림', trailing: StatusBadge(status)),
      body: AsyncBody(
        value: detail,
        builder: (alert) => switch (alert) {
          NoResponseAlert() => NoResponseDetailView(
              alert: alert,
              onAcknowledge: () => _choose(context, ref),
              onChooseAnswer: () => _choose(context, ref),
            ),
          EmergencyAlert() => EmergencyDetailView(
              alert: alert,
              onAcknowledge: () => _choose(context, ref),
            ),
        },
      ),
    );
  }
}
