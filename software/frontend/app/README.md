# 보호자 앱 (Flutter, Android)

안부등 보호자 앱. 요구사항은 [PRD](../../../docs/PRD.md) 6.3, 화면 목록은 [프런트 README](../README.md).

지금은 빈 틀이다: 첫 화면(가족 상태 자리)과 "위급하면 119" 안내만 있다. 서버 연결과 푸시는 아직 없다.

## 실행

Flutter SDK와 Android 에뮬레이터(또는 Android 폰)가 필요하다. 명령은 이 폴더(`software/frontend/app/`)에서 실행한다.

```bash
flutter pub get      # 처음 한 번
flutter run          # 켜져 있는 에뮬레이터·폰에서 실행
flutter analyze      # 정적 분석
flutter test         # 위젯 테스트
```

## 폴더

```
lib/
├── main.dart                     시작점
├── app.dart                      앱 공통 설정 (한국어, 테마)
├── screens/home_screen.dart      첫 화면 (가족 상태 F3 자리)
└── widgets/emergency_banner.dart "위급하면 119" 안내 (F7, 모든 화면)
test/widget_test.dart             첫 화면 확인
```

## 정해 둔 것 (바꿀 수 있음)

- 앱 ID `kr.eppaesi.anbu_guardian`, 앱 이름 "안부등". 푸시·서명 설정 전에 바꾸려면 `android/app/build.gradle.kts`의 `namespace`·`applicationId`와 `MainActivity.kt`의 패키지 경로를 같이 고친다.
- 색과 글자 크기는 화면 설계 확정(F1, 12.14) 전 임시 값이다.

## 올리지 않는 것

`google-services.json`, `key.properties`, `*.jks`, `.env`는 커밋하지 않는다 (저장소 `.gitignore`에 있음).
