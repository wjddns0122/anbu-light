# 안부등 보호자 앱 (Flutter, Android)

담당: 김용현. 디자인 기준: Figma "R2 shadcn 차트 · 전체 화면" 페이지의 A1~A8, B1~B8, C1~C5.

지금은 **UI만** 있다. 서버·인증·푸시·카메라·녹음은 연결하지 않았고, 데이터는 기능마다 `data/mock_*_repository.dart`가 준다.
나중에 Supabase(I3)로 바꿀 때는 `domain/*_repository.dart` 인터페이스의 새 구현을 만들고 `presentation/*_providers.dart`의 Provider만 바꾸면 된다.

## 실행

```
flutter pub get
flutter run            # Android 기기·에뮬레이터
flutter analyze
```

- 저장소 경로에 한글이 있으면(`C:\Users\김용현\...`) `flutter analyze`의 분석 서버가 멈춘다. `subst A: <저장소 경로>`로 영문 드라이브를 만들어 그 안에서 돌린다.
- 디버그 빌드에서 첫 화면(A1)의 로고를 길게 누르면 **화면 목록(`/dev`)**이 열린다. 21장을 바로 열고, 홈 상태(정상·확인 중·끊김)를 바꿔 볼 수 있다. B4 푸시 알림은 여기서만 본다.

## 구조

```
lib/
  core/theme/     색·글자·간격·모서리 토큰 (Figma 변수 이름 그대로)
  core/widgets/   버튼, 카드, 배지, 119 띠, 입력칸, 상단 막대, 구간 선택
  core/widgets/charts/  원형·막대·선 차트(fl_chart), 파형
  core/router/    go_router 경로, 하단 탭 틀
  features/<기능>/{domain, data, presentation}
    auth(F2) onboarding(F5) device_registration(F10) home(F3)
    alerts(F4) activity(F8) voice(F9) settings dev
assets/icons/     Figma icon/* (lucide) SVG
```

색·글자 크기·간격은 `core/theme`의 값만 쓴다.

## 글꼴

디자인 글꼴은 Pretendard다. 글꼴 파일은 아직 넣지 않았다 (지금은 기기 기본 글꼴로 보인다).
`assets/fonts/`에 Pretendard Regular·Medium·SemiBold·Bold를 넣고 `pubspec.yaml`의 `fonts:`에 등록하면 테마(`AppText.fontFamily`)가 그대로 쓴다.
