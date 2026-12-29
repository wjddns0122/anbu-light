// 디자인 글꼴(Pretendard)이 앱에 들어 있고, 테마가 쓰는 이름·굵기와 맞는지 본다.
// 이름이 다르거나 파일이 빠지면 오류 없이 휴대폰 기본 글꼴로 보인다.
import 'dart:convert';

import 'package:anbu_guardian/core/theme/app_typography.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('테마가 쓰는 글꼴의 네 굵기와 라이선스가 앱에 들어 있다', () async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    final family = manifest.cast<Map<String, dynamic>>().singleWhere(
      (f) => f['family'] == AppText.fontFamily,
    );
    final fonts = (family['fonts'] as List).cast<Map<String, dynamic>>();
    expect([for (final f in fonts) f['weight']], [400, 500, 600, 700]);
    for (final f in fonts) {
      final file = await rootBundle.load(f['asset'] as String);
      expect(ascii.decode(file.buffer.asUint8List(0, 4)), 'OTTO');
    }
    expect(
      await rootBundle.loadString('assets/fonts/OFL.txt'),
      contains('SIL OPEN FONT LICENSE'),
    );
  });
}
