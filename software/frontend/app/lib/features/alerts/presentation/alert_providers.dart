import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_alert_repository.dart';
import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';

final alertRepositoryProvider = Provider<AlertRepository>(
  (ref) => const MockAlertRepository(),
);

final alertListProvider = FutureProvider<AlertList>((ref) {
  ref.watch(authSessionProvider); // 로그아웃하면 다시 불러옴
  return ref.watch(alertRepositoryProvider).fetchAlerts();
});

final alertDetailProvider = FutureProvider.family<AlertDetail, String>(
  (ref, id) => ref.watch(alertRepositoryProvider).fetchDetail(id),
);

final closedAlertProvider = FutureProvider.family<ClosedAlert, String>(
  (ref, id) => ref.watch(alertRepositoryProvider).fetchClosed(id),
);

/// 보호자가 고른 답으로 알림을 닫고, 목록·상세를 다시 불러오게 한다.
/// 상세(B5·B6)와 목록(C1)의 "답 고르기"가 같이 쓴다.
extension CloseAlert on WidgetRef {
  Future<void> closeAlert(String alertId, CloseReason reason) async {
    await read(alertRepositoryProvider).close(alertId, reason);
    invalidate(alertListProvider);
    invalidate(alertDetailProvider(alertId));
    invalidate(closedAlertProvider(alertId));
  }
}

final pushPreviewProvider = FutureProvider<List<PushPreview>>(
  (ref) => ref.watch(alertRepositoryProvider).fetchPushPreviews(),
);
