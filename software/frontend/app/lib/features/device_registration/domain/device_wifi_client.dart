/// 설정 모드(보라색 불) 기기와 주고받는 것. 기기의 설정용 와이파이에 붙어 있는 동안만 된다 (F10).
library;

class DeviceInfo {
  const DeviceInfo({required this.deviceId, required this.fw});

  final String deviceId;
  final String fw;
}

/// 기기에 보이는 와이파이 하나
class DeviceNetwork {
  const DeviceNetwork({
    required this.ssid,
    required this.rssi,
    required this.open,
  });

  final String ssid;

  /// 신호 세기 (dBm, 0에 가까울수록 세다)
  final int rssi;

  /// 비밀번호가 없는 망
  final bool open;
}

class NetworkScan {
  const NetworkScan({required this.scanning, required this.networks});

  /// 아직 찾는 중이면 잠시 뒤 다시 묻는다.
  final bool scanning;
  final List<DeviceNetwork> networks;
}

enum DeviceWifiState { idle, trying, ok, fail }

class DeviceWifiStatus {
  const DeviceWifiStatus(this.state, [this.reason = 0]);

  final DeviceWifiState state;

  /// [DeviceWifiState.fail]일 때 ESP-IDF 끊김 까닭
  final int reason;
}

/// [code]: `io`(통신 실패), `not_joined`(기기 와이파이에 붙어 있지 않아 보내지 않음),
/// 기기가 거절한 `invalid_ssid`·`invalid_password`·`busy`, `bad_response`
class DeviceWifiException implements Exception {
  const DeviceWifiException(this.code);

  final String code;

  @override
  String toString() => 'DeviceWifiException($code)';
}

abstract interface class DeviceWifiClient {
  /// 앱이 기기 와이파이에 직접 붙을 수 있는지 (Android 10 이상)
  Future<bool> supported();

  /// [ssid](비밀번호 없음)에 붙는다. 사용자가 취소했거나 찾지 못하면 false.
  Future<bool> join(String ssid);

  Future<DeviceInfo> info();

  Future<NetworkScan> networks({bool rescan = false});

  /// 집 와이파이를 보낸다. 결과는 [status]로 묻는다.
  Future<void> send(String ssid, String password);

  Future<DeviceWifiStatus> status();

  /// 기기 와이파이에서 떨어진다. 여러 번 불러도 된다.
  Future<void> leave();
}
