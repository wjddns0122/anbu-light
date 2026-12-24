import '../domain/device_wifi_client.dart';

/// 기기 없이(시험, Chrome) 화면을 보는 가짜. 무엇을 보내도 연결에 성공한다.
class MockDeviceWifiClient implements DeviceWifiClient {
  String _deviceId = '';

  @override
  Future<bool> supported() async => true;

  @override
  Future<bool> join(String ssid) async {
    _deviceId = ssid.replaceFirst('AnbuLight-', '');
    return true;
  }

  @override
  Future<DeviceInfo> info() async =>
      DeviceInfo(deviceId: _deviceId, fw: '0.8.0');

  @override
  Future<NetworkScan> networks({bool rescan = false}) async =>
      const NetworkScan(
        scanning: false,
        networks: [
          DeviceNetwork(ssid: '우리집', rssi: -50, open: false),
          DeviceNetwork(ssid: '손님용', rssi: -76, open: true),
        ],
      );

  @override
  Future<void> send(String ssid, String password) async {}

  @override
  Future<DeviceWifiStatus> status() async =>
      const DeviceWifiStatus(DeviceWifiState.ok);

  @override
  Future<void> leave() async {}
}
