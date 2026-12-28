import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/device_wifi_client.dart';

/// 받는 쪽은 `MainActivity.kt`. 와이파이 이름과 비밀번호는 기록하지 않는다.
const deviceWifiChannel = MethodChannel('kr.anbulight/device_wifi');

class PlatformDeviceWifiClient implements DeviceWifiClient {
  const PlatformDeviceWifiClient();

  @override
  Future<bool> supported() => _ask('supported');

  @override
  Future<bool> join(String ssid) => _ask('join', {'ssid': ssid});

  @override
  Future<void> leave() => _ask('leave');

  Future<bool> _ask(String method, [Object? arguments]) async {
    try {
      return await deviceWifiChannel.invokeMethod<bool>(method, arguments) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<DeviceInfo> info() => _call(
    'GET',
    '/api/info',
    (json) => DeviceInfo(
      deviceId: json['device_id'] as String,
      fw: json['fw'] as String,
    ),
  );

  @override
  Future<NetworkScan> networks({bool rescan = false}) => _call(
    'GET',
    rescan ? '/api/networks?rescan=1' : '/api/networks',
    (json) => NetworkScan(
      scanning: json['scanning'] as bool,
      networks: [
        for (final n in json['networks'] as List)
          DeviceNetwork(
            ssid: (n as Map)['ssid'] as String,
            rssi: n['rssi'] as int,
            open: n['open'] as bool,
          ),
      ],
    ),
  );

  @override
  Future<void> send(String ssid, String password) => _call(
    'POST',
    '/api/wifi',
    (_) {},
    body:
        'ssid=${Uri.encodeQueryComponent(ssid)}'
        '&pass=${Uri.encodeQueryComponent(password)}',
  );

  @override
  Future<DeviceWifiStatus> status() => _call(
    'GET',
    '/api/status',
    (json) => DeviceWifiStatus(
      DeviceWifiState.values.byName(json['state'] as String),
      json['reason'] as int? ?? 0,
    ),
  );

  Future<T> _call<T>(
    String method,
    String path,
    T Function(Map<String, dynamic> json) read, {
    String? body,
  }) async {
    final Map<String, dynamic>? response;
    try {
      response = await deviceWifiChannel.invokeMapMethod<String, dynamic>(
        'request',
        {'method': method, 'path': path, 'body': body},
      );
    } on PlatformException catch (e) {
      throw DeviceWifiException(e.code);
    } on MissingPluginException {
      throw const DeviceWifiException('not_joined');
    }
    try {
      final json = jsonDecode(response!['body'] as String);
      final status = response['status'] as int;
      if (status >= 200 && status < 300) {
        return read(json as Map<String, dynamic>);
      }
      throw DeviceWifiException((json as Map)['error'] as String);
    } on DeviceWifiException {
      rethrow;
    } catch (_) {
      // 원인 오류에는 응답(와이파이 이름)이 들어 있을 수 있어 넘기지 않는다.
      throw const DeviceWifiException('bad_response');
    }
  }
}
