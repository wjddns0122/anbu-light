import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/mock_registration_repository.dart';
import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

final registrationRepositoryProvider = Provider<RegistrationRepository>(
  (ref) => const MockRegistrationRepository(),
);

// 보호자마다 다르므로 로그인 상태가 바뀌면 다시 불러온다.
final registrationInfoProvider = FutureProvider<RegistrationInfo>((ref) {
  ref.watch(authSessionProvider);
  return ref.watch(registrationRepositoryProvider).fetchInfo();
});
