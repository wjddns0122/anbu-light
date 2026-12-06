import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_alert_repository.dart';
import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';

final alertRepositoryProvider = Provider<AlertRepository>(
  (ref) => MockAlertRepository(),
);

// 알림은 사람마다 다르므로 로그인 상태가 바뀌면 모두 다시 불러온다.

final alertListProvider = FutureProvider<AlertList>((ref) {
  ref.watch(authSessionProvider);
  return ref.watch(alertRepositoryProvider).fetchAlerts();
});

final alertDetailProvider = FutureProvider.family<AlertDetail, String>((
  ref,
  id,
) {
  ref.watch(authSessionProvider);
  return ref.watch(alertRepositoryProvider).fetchDetail(id);
});

final closedAlertProvider = FutureProvider.family<ClosedAlert, String>((
  ref,
  id,
) {
  ref.watch(authSessionProvider);
  return ref.watch(alertRepositoryProvider).fetchClosed(id);
});

/// 알림 처리 (PRD F4: 확인함, 방문 요청, 종료 + 사유).
/// 처리한 뒤 목록·상세를 다시 불러오게 한다.
///
/// 화면이 닫힌 뒤에도 쓸 수 있게 화면의 ref가 아니라 이 provider의 ref를 쓴다.
class AlertActions {
  AlertActions(this._ref);

  final Ref _ref;

  AlertRepository get _repo => _ref.read(alertRepositoryProvider);

  Future<void> acknowledge(String alertId) async {
    await _repo.acknowledge(alertId);
    _refresh(alertId);
  }

  Future<void> requestVisit(String alertId) async {
    await _repo.requestVisit(alertId);
    _refresh(alertId);
  }

  Future<void> close(String alertId, CloseReason reason) async {
    await _repo.close(alertId, reason);
    _refresh(alertId);
    _ref.invalidate(closedAlertProvider(alertId));
  }

  void _refresh(String alertId) {
    _ref.invalidate(alertListProvider);
    _ref.invalidate(alertDetailProvider(alertId));
  }
}

final alertActionsProvider = Provider<AlertActions>(AlertActions.new);

final pushPreviewProvider = FutureProvider<List<PushPreview>>(
  (ref) => ref.watch(alertRepositoryProvider).fetchPushPreviews(),
);
