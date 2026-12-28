import 'package:shared_preferences/shared_preferences.dart';

import '../domain/text_size.dart';

/// 이 폰의 앱 저장 공간에 둔다. 앱을 지우면 함께 지워진다.
class PrefsTextSizeStore implements TextSizeStore {
  PrefsTextSizeStore() : _prefs = SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const _key = 'text_size';

  @override
  Future<TextSize?> read() async =>
      TextSize.fromName(await _prefs.getString(_key));

  @override
  Future<void> write(TextSize size) => _prefs.setString(_key, size.name);
}

/// 앱을 끄면 사라진다 (개발용, 시험)
class MemoryTextSizeStore implements TextSizeStore {
  TextSize? size;

  @override
  Future<TextSize?> read() async => size;

  @override
  Future<void> write(TextSize size) async => this.size = size;
}
