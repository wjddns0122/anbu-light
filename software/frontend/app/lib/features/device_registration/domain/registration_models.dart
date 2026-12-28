/// QR이나 직접 입력으로 받은 기기 ID와 등록 코드 (I3 6절 "QR 등록 코드")
class DeviceClaim {
  const DeviceClaim({required this.deviceId, required this.code});

  final String deviceId;

  /// 기기 등록에 한 번만 쓰는 코드. 화면·로그에 남기지 않는다.
  final String code;

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,32}$');

  /// 등록 코드 16자. 라벨 프로그램과 같은 글자만 받는다 (0·1은 코드에 없다,
  /// B9 `new_claim_code`).
  static final _code = RegExp(r'^[A-Z2-9]{16}$');

  /// 라벨 프로그램(`hardware/tools/qr_label.py`)이 받는 모양 그대로다.
  /// 그 밖의 모양(소문자 코드, % 표기, 다른 값이 붙은 주소)은 우리 라벨이 아니다.
  static final _qr = RegExp(
    r'^anbu-light://device/([A-Za-z0-9_-]{1,32})\?c=([A-Z2-9]{16})$',
  );

  /// `anbu-light://device/<기기 ID>?c=<등록 코드>`. 다른 QR이면 null.
  static DeviceClaim? fromQr(String raw) {
    final m = _qr.firstMatch(raw);
    return m == null ? null : DeviceClaim(deviceId: m[1]!, code: m[2]!);
  }

  /// 한 번에 여러 QR이 보이면 안부등 것을, 없으면 첫 번째 것을 고른다.
  static String? pickQr(Iterable<String> codes) =>
      codes.where((c) => fromQr(c) != null).firstOrNull ?? codes.firstOrNull;

  /// 라벨을 보고 넣은 값. 코드는 띄어 쓰거나 `-`로 끊거나 소문자로 넣어도 된다.
  /// 모양이 틀리면 null.
  static DeviceClaim? fromInput(String deviceId, String code) {
    final id = deviceId.trim();
    final c = code.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    return _id.hasMatch(id) && _code.hasMatch(c)
        ? DeviceClaim(deviceId: id, code: c)
        : null;
  }
}

/// 등록한 가구와 기기
class RegisteredHousehold {
  const RegisteredHousehold({
    required this.householdId,
    required this.alias,
    this.deviceId,
    this.lastSeenAt,
    this.installedAt,
  });

  final String householdId;
  final String alias;
  final String? deviceId;

  /// 서버가 기기 소식을 마지막으로 받은 시각
  final DateTime? lastSeenAt;

  /// 기기를 이 가구에 연결한 시각
  final DateTime? installedAt;

  /// 이 가구에 연결한 뒤 소식이 오고 있는지. 10분은 끊김 기준과 같다 (PRD 8장).
  /// 등록 전에 시험으로 켠 기기의 소식은 세지 않는다.
  bool connected(DateTime now) =>
      lastSeenAt != null &&
      (installedAt == null || !lastSeenAt!.isBefore(installedAt!)) &&
      now.difference(lastSeenAt!) < const Duration(minutes: 10);
}
