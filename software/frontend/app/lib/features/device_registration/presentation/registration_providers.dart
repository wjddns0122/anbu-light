import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_registration_repository.dart';
import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

final registrationRepositoryProvider = Provider<RegistrationRepository>(
  (ref) => const MockRegistrationRepository(),
);

final registrationInfoProvider = FutureProvider<RegistrationInfo>(
  (ref) => ref.watch(registrationRepositoryProvider).fetchInfo(),
);
