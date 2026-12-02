import 'package:flutter_test/flutter_test.dart';

import 'package:anbu_guardian/app.dart';
import 'package:anbu_guardian/widgets/emergency_banner.dart';

void main() {
  testWidgets('첫 화면에 앱 이름과 119 안내가 보인다', (tester) async {
    await tester.pumpWidget(const AnbuApp());
    await tester.pumpAndSettle();

    expect(find.text('안부등'), findsOneWidget);
    expect(find.text('가족 상태'), findsOneWidget);
    expect(find.text(EmergencyBanner.title), findsOneWidget);
    expect(find.text(EmergencyBanner.detail), findsOneWidget);
  });
}
