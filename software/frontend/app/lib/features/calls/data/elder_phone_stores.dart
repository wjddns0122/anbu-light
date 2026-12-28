import 'package:shared_preferences/shared_preferences.dart';

import '../domain/elder_phone.dart';

/// 이 폰의 앱 저장 공간에 둔다. 앱을 지우면 함께 지워진다.
/// (`AndroidManifest.xml`의 `allowBackup="false"`로 클라우드 백업에도 넣지 않는다)
class PrefsElderPhoneStore implements ElderPhoneStore {
  PrefsElderPhoneStore() : _prefs = SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static String _key(String householdId) => 'elder_phone.$householdId';

  @override
  Future<String?> read(String householdId) =>
      _prefs.getString(_key(householdId));

  @override
  Future<void> write(String householdId, String? phone) => phone == null
      ? _prefs.remove(_key(householdId))
      : _prefs.setString(_key(householdId), phone);
}

/// 앱을 끄면 사라진다 (개발용, 시험)
class MemoryElderPhoneStore implements ElderPhoneStore {
  final phones = <String, String>{};

  @override
  Future<String?> read(String householdId) async => phones[householdId];

  @override
  Future<void> write(String householdId, String? phone) async {
    if (phone == null) {
      phones.remove(householdId);
    } else {
      phones[householdId] = phone;
    }
  }
}
