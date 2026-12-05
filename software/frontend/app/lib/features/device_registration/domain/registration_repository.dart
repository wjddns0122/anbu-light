import 'registration_models.dart';

abstract interface class RegistrationRepository {
  Future<RegistrationInfo> fetchInfo();
}
