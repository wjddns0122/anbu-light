import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_alert_repository.dart';
import '../domain/alert_models.dart';
import '../domain/alert_repository.dart';

final alertRepositoryProvider =
    Provider<AlertRepository>((ref) => const MockAlertRepository());

final alertListProvider = FutureProvider<AlertList>(
  (ref) => ref.watch(alertRepositoryProvider).fetchAlerts(),
);

final alertDetailProvider = FutureProvider.family<AlertDetail, String>(
  (ref, id) => ref.watch(alertRepositoryProvider).fetchDetail(id),
);

final closedAlertProvider = FutureProvider.family<ClosedAlert, String>(
  (ref, id) => ref.watch(alertRepositoryProvider).fetchClosed(id),
);

final pushPreviewProvider = FutureProvider<List<PushPreview>>(
  (ref) => ref.watch(alertRepositoryProvider).fetchPushPreviews(),
);
