// test/ 아래 모든 시험에 먼저 적용한다 (flutter_test가 이 파일을 찾아 부른다).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // 누르려던 것이 다른 것(위쪽 안내 등)에 가려 있으면 경고만 찍고 지나가지 않고 실패로 본다.
  // 가려진 버튼을 누른 시험이 아무 일 없이 통과하지 않게 한다.
  WidgetController.hitTestWarningShouldBeFatal = true;
  await testMain();
}
