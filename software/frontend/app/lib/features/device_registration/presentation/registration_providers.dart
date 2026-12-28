import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/server_read.dart';
import '../../alerts/presentation/alert_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../home/presentation/home_providers.dart';
import '../data/mock_device_wifi_client.dart';
import '../data/mock_registration_repository.dart';
import '../domain/device_wifi_client.dart';
import '../domain/registration_models.dart';
import '../domain/registration_repository.dart';
import 'widgets/qr_viewfinder.dart';

final registrationRepositoryProvider = Provider<RegistrationRepository>(
  (ref) => const MockRegistrationRepository(),
);

/// QR을 읽으면 [onCode]를 부르는 카메라 칸
typedef QrScannerBuilder = Widget Function(ValueChanged<String> onCode);

/// 폰에서는 `main.dart`가 실제 카메라로 바꾼다. 카메라가 없는 곳(시험, Chrome)은
/// 칸을 누르면 개발용 QR을 읽은 것으로 친다.
final qrScannerProvider = Provider<QrScannerBuilder>(
  (ref) =>
      (onCode) => GestureDetector(
        onTap: () => onCode(MockRegistrationRepository.qr),
        child: const QrViewfinder(),
      ),
);

/// 폰에서는 `main.dart`가 `MainActivity.kt`로 바꾼다. 시험과 Chrome은 가짜 기기를 쓴다.
final deviceWifiClientProvider = Provider<DeviceWifiClient>(
  (ref) => MockDeviceWifiClient(),
);

/// QR에서 읽은 기기. 직접 입력이면 null이다.
/// 등록 코드가 들어 있어 경로에 넣지 않고, 로그인이 바뀌거나 등록이 끝나면 비운다.
class ScannedDevice extends Notifier<DeviceClaim?> {
  @override
  DeviceClaim? build() {
    ref.watch(authSessionProvider);
    return null;
  }

  void set(DeviceClaim? claim) => state = claim;
}

final scannedDeviceProvider = NotifierProvider<ScannedDevice, DeviceClaim?>(
  ScannedDevice.new,
);

final registrationActionsProvider = Provider<RegistrationActions>(
  RegistrationActions.new,
);

class RegistrationActions {
  const RegistrationActions(this._ref);

  final Ref _ref;

  /// 등록하고 그 가구를 보고 있는 가구로 고른다.
  /// 이름은 다시 보내도 되므로 되돌릴 수 없는 기기 등록보다 먼저 보낸다.
  Future<void> register(
    DeviceClaim claim, {
    required String alias,
    required String name,
  }) async {
    final repo = _ref.read(registrationRepositoryProvider);
    if (name.isNotEmpty) await repo.updateName(name).timeout(serverTimeout);
    final id = await repo.register(claim, alias).timeout(serverTimeout);
    if (!_ref.read(authSessionProvider)) return; // 그사이 로그아웃함
    _ref.read(scannedDeviceProvider.notifier).set(null);
    _ref.read(selectedHouseholdProvider.notifier).select(id);
    _ref.invalidate(homeStateProvider);
    _ref.invalidate(alertListProvider);
  }
}

/// 보고 있는 가구와 기기 (와이파이 설정, 등록 완료)
final registeredHouseholdProvider =
    FutureProvider.autoDispose<RegisteredHousehold?>((ref) {
      ref.watch(authSessionProvider);
      return ref
          .watch(registrationRepositoryProvider)
          .fetchHousehold(ref.watch(selectedHouseholdProvider))
          .timeout(serverTimeout);
    }, retry: noRetry);

/// 등록 실패를 보호자가 읽을 글로
String registrationErrorText(Object error) => error is RegistrationException
    ? error.message
    : '등록하지 못했어요. 인터넷 연결을 확인하고 다시 시도해 주세요.';
