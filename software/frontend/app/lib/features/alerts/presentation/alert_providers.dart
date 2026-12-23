import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../home/presentation/home_providers.dart';
import '../data/mock_alert_repository.dart';
import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';

final alertRepositoryProvider = Provider<AlertRepository>(
  (ref) => MockAlertRepository(),
);

// 알림은 사람마다 다르므로 로그인 상태가 바뀌면 모두 다시 불러온다.
// 화면을 떠나면 버려서 다음에 로그인한 사람에게 앞사람의 알림이 남지 않는다.

final alertListProvider = FutureProvider.autoDispose<AlertList>((ref) {
  ref.watch(authSessionProvider);
  return ref
      .watch(alertRepositoryProvider)
      .fetchAlerts()
      .timeout(serverTimeout);
}, retry: noRetry);

final alertDetailProvider = FutureProvider.autoDispose
    .family<AlertDetail, String>((ref, id) {
      ref.watch(authSessionProvider);
      return ref
          .watch(alertRepositoryProvider)
          .fetchDetail(id)
          .timeout(serverTimeout);
    }, retry: noRetry);

final closedAlertProvider = FutureProvider.autoDispose
    .family<ClosedAlert, String>((ref, id) {
      ref.watch(authSessionProvider);
      return ref
          .watch(alertRepositoryProvider)
          .fetchClosed(id)
          .timeout(serverTimeout);
    }, retry: noRetry);

/// 알림 처리 (PRD F4: 확인함, 방문 요청, 종료 + 사유).
/// 처리한 뒤 목록·상세·홈을 다시 불러오게 한다.
///
/// 화면이 닫힌 뒤에도 쓸 수 있게 화면의 ref가 아니라 이 provider의 ref를 쓴다.
class AlertActions {
  AlertActions(this._ref);

  final Ref _ref;

  AlertRepository get _repo => _ref.read(alertRepositoryProvider);

  Future<void> acknowledge(String alertId) async {
    await _send(alertId, _repo.acknowledge(alertId));
  }

  Future<void> requestVisit(String alertId) async {
    await _send(alertId, _repo.requestVisit(alertId));
  }

  Future<void> close(String alertId, CloseReason reason) async {
    await _send(alertId, _repo.close(alertId, reason));
    _ref.invalidate(closedAlertProvider(alertId));
  }

  /// 실패해도 다시 읽는다. 받아 둔 화면이 옛것이거나(예: 그사이 닫힘), 대답만 받지 못하고
  /// 서버에서는 처리됐을 수 있다.
  Future<void> _send(String alertId, Future<void> request) async {
    try {
      await request.timeout(serverTimeout);
    } finally {
      _refresh(alertId);
    }
  }

  void _refresh(String alertId) {
    _ref.invalidate(alertListProvider);
    _ref.invalidate(alertDetailProvider(alertId));
    _ref.invalidate(homeStateProvider);
  }
}

final alertActionsProvider = Provider<AlertActions>(AlertActions.new);

final pushPreviewProvider = FutureProvider<List<PushPreview>>(
  (ref) => ref.watch(alertRepositoryProvider).fetchPushPreviews(),
);
