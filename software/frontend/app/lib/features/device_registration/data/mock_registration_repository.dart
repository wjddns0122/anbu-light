import '../../home/data/mock_home_repository.dart';
import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';

/// 개발용. 어떤 기기든 등록된다.
class MockRegistrationRepository implements RegistrationRepository {
  const MockRegistrationRepository();

  /// 개발용 카메라 칸을 누르면 읽은 것으로 치는 QR
  static const qr = 'anbu-light://device/anbu-005?c=ABCDEFGHJKLMNPQR';

  @override
  Future<bool> hasHousehold() async => false;

  @override
  Future<void> updateName(String name) async {}

  @override
  Future<String> register(DeviceClaim claim, String alias) async =>
      MockHomeRepository.normalId;

  @override
  Future<RegisteredHousehold?> fetchHousehold(String? householdId) async =>
      RegisteredHousehold(
        householdId: MockHomeRepository.normalId,
        alias: '하계동 E',
        deviceId: 'anbu-005',
        lastSeenAt: DateTime.now(),
      );
}
