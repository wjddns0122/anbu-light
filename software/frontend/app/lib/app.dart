import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/home_screen.dart';

/// 보호자 앱의 뿌리. 모든 화면에 공통인 설정(한국어, 테마)을 둔다.
class AnbuApp extends StatelessWidget {
  const AnbuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '안부등',
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // 색과 글자 크기는 화면 설계 확정(F1, 12.14) 전 임시 값이다.
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1F5FA8)),
      ),
      home: const HomeScreen(),
    );
  }
}
