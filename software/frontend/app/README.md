# 안부등 보호자 앱 (Flutter, Android)

담당: 김용현. 디자인 기준: Figma "R2 shadcn 차트 · 전체 화면" 페이지의 A0~A8, B1~B13, C1~C6.

글자 크기(F13, 화면 A0)는 처음 켤 때 로그인 전에 한 번 묻는다 (보통 1.0 · 크게 1.15 · 아주 크게 1.3). 고른 배율을 휴대폰의 글자 크기에 곱해 앱 전체(`MaterialApp.builder`의 `TextSizeScope`)에 적용하고, 2배에서 멈춘다. 고른 값은 이 폰에만 둔다(`SharedPreferences`). 설정 → 글자 크기에서 바꾼다. 개발용 실행과 시험은 "보통"을 고른 것으로 친다.

로그인(F2)은 Supabase Auth 이메일 6자리 코드로, 알림(F4: 목록·상세·확인·방문 요청·닫기·처리 완료)은 I3의 `alerts`·`alert_actions`·`device_status`·`hourly_activity`와 함수로 연결했다 (`features/alerts/data/supabase_alert_repository.dart`, 서버 값 → 화면 글자는 `alert_presenter.dart`). 홈(F3)은 `household_status`·`hourly_activity`·`device_status`로 연결했다 (`features/home/data/supabase_home_repository.dart`, `home_presenter.dart`). 가구를 고르지 않았으면 가장 급한 가구(`status_rank` 순서)를 보이고, 연결된 가구가 없으면 "연결된 가구가 없어요"를 보인다. 로그인해 있는 동안 홈·알림·활동은 1분마다, 앱으로 돌아올 때, 푸시를 눌러 열 때, 알림을 처리한 뒤 서버에서 다시 읽는다. 켜져 있는 동안 푸시가 와도 바로 다시 읽는다. 다시 읽기가 실패하면 받아 둔 화면을 두고 옛 값일 수 있다고 알린다. 판정값(3번 여쭤봄, 15℃·33℃)은 I3 7절대로 앱 상수다. 무동작 판정값(확인 시작, 기본 8시간)과 밤(기본 22~7시)은 가구의 생활 시간(F14)을 읽어 쓴다. 활동(F8)은 `hourly_activity`·`alerts`·`device_status`로 연결했다 (`features/activity/data/supabase_activity_repository.dart`, `activity_presenter.dart`). 기록이 없는 시간은 0이 아니라 빈 칸으로 보이고(I3 7절), 서버가 시험 모드 기록을 집계에서 빼므로 시험 모드 기기는 0회 대신 "시험 모드라 … 넣지 않았어요"를 보인다. 알림 이유는 지난 30일의 시험이 아닌 알림만 센다. 개발용 화면과 시험은 기능마다 `data/mock_*_repository.dart`의 가짜 데이터를 쓴다. 기기 등록(F10)은 `register_device`로 연결했다 (`features/device_registration/data/supabase_registration_repository.dart`). 카메라(`mobile_scanner`)로 QR을 읽거나 번호와 등록 코드를 직접 넣는다. 카메라가 없는 곳(시험, Chrome)은 카메라 칸을 누르면 개발용 QR을 읽은 것으로 친다. 이미 가구가 있으면 로그인 뒤 등록을 건너뛴다. 등록 코드는 화면·경로·로그에 남기지 않는다. 푸시(F5)는 FCM으로 받는다. 가족 음성(F9)은 폰에서 16 kHz 모노 WAV로 녹음해(`record`) Storage 버킷 `voice`에 올리고 `add_voice_message`로 남긴다 (`features/voice/data/supabase_voice_repository.dart`). 폰이 16 kHz를 주지 않으면 44.1 kHz로 녹음해 앱에서 바꾼다. 녹음한 소리는 저장하기 전까지 메모리에만 있고 파일로 남기지 않는다. 카메라처럼 마이크·스피커도 시험과 Chrome에서는 가짜를 쓴다.
와이파이 설정(A6)은 앱이 `WifiNetworkSpecifier`(Android 10 이상)로 기기의 설정용 AP에 붙어 기기의 HTTP API(`http://192.168.4.1/api/...`)로 집 와이파이를 보낸다 (`features/device_registration/data/platform_device_wifi_client.dart`, `MainActivity.kt`). 붙지 못하거나 낮은 버전이면 휴대폰 설정으로 직접 연결하는 안내를 보인다. 시험과 Chrome은 가짜 기기를 쓴다.
음성 바로 보내기(F12, 서버 B13·기기 H13)는 홈 "음성 보내기" → 녹음(B10, 최대 30초) → Storage 버킷 `voice-push`의 `<가구 id>/<uuid>.wav`에 올리고 `send_voice_push`로 보낸 뒤, 전달 상태(B11)에서 `voice_pushes` 행을 1초마다 최대 2분 동안 다시 읽어 보냄·기기가 받음·재생 끝·들으셨어요를 보인다 (`features/voice_push/`). 기기는 고정 크기로 트므로 가장 큰 소리를 0.9 FS(29491)로 맞춰 올린다. 한국 시간 22~7시에 보내면 B12에서 "아침 7시에 틀기"(기본)와 "지금 바로 틀기"를 고른다. 같은 녹음을 다시 보내면 같은 파일 이름을 써서 기기가 두 번 틀지 않는다. 서버(`be/voice-push`)가 배포되기 전에는 "아직 준비 중인 기능이에요"가 뜬다.
생활 시간(F14, 서버 B14·기기 H14)은 설정(C5) "가구 · 기기"의 "생활 시간" 줄(지금 값 요약, 외출 중이면 아래 줄에 "외출 중") → C6에서 주무시는 시간(시작·끝, 10분 단위, 자정을 넘어도 되고 길이 3~14시간), 확인 시작(4·6·8·12시간), 외출·부재(켜기 + 끝 시각)를 정해 `update_household_settings`로 저장한다 (`features/life_settings/`). 외출 빠른 선택 "오늘 저녁까지"(지났으면 내일)·"내일까지"·"3일"은 한국 시간 18시에 끝나고, "날짜 고르기"는 30일 안의 날짜·시각(10분 단위)을 고른다. 처음 켜면 가장 짧은 "오늘 저녁까지"다. 값은 표 `household_settings`에서 읽고(행이 없으면 기본값 22~7시·8시간), 바꾼 사람과 시각(`updated_by`·`updated_at`)을 C6 아래에 보인다. 홈(B1~B3)의 확인 시작·밤 글과 활동 탭(C2)의 밤 띠는 가구의 값을 따른다. 외출 중이면 정상·확인 중·끊김 홈의 가구 이름 아래에 B13 "외출 중" 줄과 "집에 오셨어요 · 부재 끝내기"(다른 값은 두고 외출만 끝냄)를 두고, 끊김 홈은 보호자·기관 알림 단계 대신 쉰다고 보인다. 알림·비상 홈에는 두지 않는다. 서버(`be/life-settings`)가 배포되기 전(표가 없음)에는 C6이 기본값을 읽기 전용으로 보이고 저장하면 "아직 준비 중인 기능이에요"가 뜬다. 홈·활동은 기본값으로 보인다.
아직 연결하지 않은 버튼은 누르면 "아직 준비 중인 기능이에요"가 뜬다 (`notReady(` 로 찾는다). 119 전화는 실제 전화 앱을 연다. "위급하면 119"는 위급할 때만 보인다 (팀장 결정 12.24): 진행 중인 알림의 상세(B5·온도·끊김)와 알림 상태의 홈은 화면 아래에 띠를 고정하고, 비상(B6 상세, B9 홈)은 띠 대신 큰 "119에 전화하기" 버튼이 먼저 있다. 로그인·등록·정상 홈·목록·활동·설정에는 두지 않는다.
짧은 안내(저장했어요, 실패 까닭, 마이크 권한 등)는 화면 위쪽, 상태 표시줄 바로 아래에 띄운다 (`showAppMessage` → `core/widgets/app_notice.dart`). 119 띠를 위급할 때만 두면서 화면 맨 아래가 주 버튼 자리가 되었고, 아래에 뜨는 SnackBar는 그 버튼을 가려 누를 수 없게 했기 때문이다. 안내는 다 뜬 뒤 4초가 지나면 저절로 닫히고, 누르거나 위로 밀어도 닫힌다. 새 안내가 오면 앞의 것을 바로 바꾸고, 화면을 옮겨도 남는다. "설정 열기" 같은 버튼을 하나 둘 수 있다. 떠 있는 동안 위쪽의 뒤로 가기를 가릴 수 있다 (누르면 닫힌다). 화면 읽기는 뜰 때 읽어 준다.
나중에 Supabase(I3)로 바꿀 때는 `domain/*_repository.dart` 인터페이스의 새 구현을 만들고 `presentation/*_providers.dart`의 Provider만 바꾸면 된다.

## 실행

Flutter 3.47.8 (CI `.github/workflows/frontend.yml`과 같은 버전)

```
flutter pub get
flutter run            # Android 기기·에뮬레이터
flutter analyze        # CONTRIBUTING.md 5절 검증
flutter test
```

## Supabase 연결

주소와 publishable 키는 저장소에 올리지 않고 빌드할 때 넣는다.

```
cp config/supabase.example.json config/supabase.json   # 값은 직접 채운다 (.gitignore에 있음)
flutter run --dart-define-from-file=config/supabase.json
flutter build apk --release --dart-define-from-file=config/supabase.json
```

- 값은 Supabase 대시보드 → Project Settings → API Keys의 **publishable 키**(`sb_publishable_`로 시작)다. secret 키(`sb_secret_`, 옛 `service_role`)는 넣지 않는다.
- 값 없이 띄우면 개발용 가짜 로그인(6자리면 통과)을 쓴다. 배포용(`--release`) 빌드는 값이 없으면 시작하지 않는다.
- 로그인 코드 메일의 템플릿에 `{{ .Token }}`이 있어야 6자리 코드가 간다. 기본 메일 발송은 한도가 작아서, 시범 운영 전에 SMTP를 설정한다 (백엔드).

## Firebase 푸시

푸시 받기(F5)는 FCM이다. 보내는 쪽은 백엔드 B6, 약속은 `software/backend/docs/B6_푸시.md` 3절.

- Firebase 콘솔에서 받은 `google-services.json`을 `android/app/`에 둔다 (`.gitignore`에 있음, 올리지 않는다). 있으면 빌드 때 Firebase가 켜진다.
- 없으면 푸시 없이 뜬다 (개발용 빌드, Chrome, 위젯 시험). 배포용(`--release`) 빌드는 없으면 시작하지 않는다.
- CI는 저장소 Secrets `GOOGLE_SERVICES_JSON`(파일 내용 그대로)이 있으면 그 파일로 APK를 만든다.
- **서비스 계정 키(비공개 키 JSON)는 앱에 넣지 않는다.** 서버(Supabase secrets)에만 둔다.
- 로그인해 있는 동안 토큰을 `register_push_token`으로 등록하고(바뀐 토큰도), 로그아웃 전에 `unregister_push_token`으로 해제한다. 등록이 실패해도 앱은 막지 않고 다음에 열 때 다시 등록한다.
- 알림 채널 `anbu_alerts`(중요도 높음)를 앱이 만든다. 앱이 켜져 있을 때 온 푸시는 `flutter_local_notifications`로 띄운다. 로그인해 있으면 알림을 눌렀을 때 `data.alert_id`의 알림 상세(F4)를 연다.
- A3 "알림 허용하고 계속"이 Android 13 이상의 알림 권한을 묻는다.
- 서버 없이 폰이 받는지 보기: 디버그 빌드의 화면 목록(`/dev`) → "푸시 토큰 복사" → Firebase 콘솔 → Messaging → 새 캠페인(알림) → "테스트 메시지 전송"에 토큰을 넣는다. 이 메시지에는 `alert_id`가 없어 눌러도 상세는 열리지 않는다.

## 개발 참고

- 저장소 경로에 한글이 있으면(`C:\Users\김용현\...`) `flutter analyze`의 분석 서버가 멈춘다. `subst A: <저장소 경로>`로 영문 드라이브를 만들어 그 안에서 돌린다.
- PR마다 CI가 디버그 APK를 만든다 (`.github/workflows/frontend.yml`의 apk job). Actions 실행 화면 → Artifacts → `anbu-guardian-debug-apk`에서 받아 안드로이드폰에 설치한다. 7일 동안 둔다. 저장소 Secrets에 `SUPABASE_URL`·`SUPABASE_PUBLISHABLE_KEY`가 없으면 가짜 로그인으로 빌드된다.
- 디버그 빌드에서 첫 화면(A1)의 로고를 길게 누르면 **화면 목록(`/dev`)**이 열린다. 21장을 바로 열고, 홈 상태(정상·확인 중·끊김·알림·비상)를 바꿔 볼 수 있다. B4 푸시 알림은 여기서만 본다.

## 구조

```
lib/
  core/domain/    PRD 8장 공통 용어 (가구 상태)
  core/theme/     색·글자·간격·모서리 토큰 (Figma 변수 이름 그대로)
  core/widgets/   버튼, 카드, 배지, 119 띠, 입력칸, 상단 막대, 구간 선택, 전화, 위쪽 안내
  core/widgets/charts/  원형·막대·선 차트(fl_chart), 파형
  core/platform/  휴대폰 설정 화면 열기 (`MainActivity.kt`)
  core/router/    go_router 경로, 하단 탭 틀
  features/<기능>/{domain, data, presentation}
    calls(어르신께 전화) text_size(F13 글자 크기, A0) voice_push(F12) life_settings(F14 생활 시간, C6·B13)
    auth(F2) onboarding(F5) device_registration(F10) home(F3)
    push(F5) alerts(F4) activity(F8) voice(F9) settings dev
assets/icons/     Figma icon/* (lucide) SVG
assets/brand/     로고 "집 + 빛" SVG (Figma 로고 시안 3). 앱 아이콘은 android/app/src/main/res의 같은 그림
                  (8 이상 벡터, 7 이하 PNG는 tool/make_launcher_icons.py). 알림 작은 아이콘은 흰 집(ic_stat_notify)
test/             로그인(F2), 푸시(F5), 알림 서버 연결(F4), 홈 서버 연결(F3), 기기 등록(F10), 가족 음성(F9), 전화·설정·방문 결과, 화면 이동, 알림 처리(F4), 위급할 때만 119(F7), 글자 2배·글자 크기(F13), 음성 바로 보내기(F12), 생활 시간(F14), 위쪽 안내, 상태 용어
```

색·글자 크기·간격은 `core/theme`의 값만 쓴다.

## Figma와 다르게 만든 것

규칙(PRD, `software/frontend/README.md` 디자인 규칙)과 Figma가 다른 곳은 규칙을 따랐다. Figma도 맞춰 고쳐야 한다.

| 무엇 | Figma | 앱 | 근거 |
|---|---|---|---|
| 119 띠 (B5) | 본문 맨 아래 (스크롤하면 사라짐) | 화면 아래 고정, 누르면 119 전화. 위급할 때만 | 알림 중에는 스크롤해도 보여야 함 |
| A0 "보통" 설명 | "지금 크기" | "기본 크기" | 설정에서 다시 열면 지금 크기가 "보통"이 아닐 수 있음 |
| B2 확인 중 색 | 파랑 | 노랑 (상태 배지와 같음) | 디자인 규칙 "노랑 확인 요청" |
| C1 진행 중 알림 카드 | 노랑 | 빨강 (상태 배지와 같음) | 디자인 규칙 "빨강 알림·비상" |
| B5·B6 "확인했어요" | 답 고르기(B7)를 엶 | 확인함만 남기고 알림은 열어 둠 | PRD 5장 `발생 → 확인함 → (방문 요청) → 종료` |
| B7 답 | 방문 요청 포함 5개 | 정상·외출·병원·119 이송·기기 문제·오작동 6개. 방문 요청은 B5·B6의 따로 버튼 | PRD 5장 종료 사유, DB `close_reason` |
| 홈 알림 상태 | 없음 | 알림 요약 + 상세로 가기 + 119 띠 | PRD F3 "알림" 상태 |
| B9 홈 · 비상 | 오늘 시간대별 움직임 카드 | 움직임 카드 대신 처리 상황 글과 "알림 열고 처리하기" | 알림 상태의 홈은 시간별 움직임을 읽지 않음, 닫기는 상세에서 |
| B1 정상 시각 | "10:05" | "10:05 기준" | 디자인 규칙 "시각을 같이 쓴다" |
| 작은 버튼 | 28~44 | 모양은 그대로, 누르는 곳은 48 이상 | Android 접근성 48dp |
| A2 코드 입력 시간 | "9:12 안에 입력" | "1시간 안에 입력" | Supabase 코드 만료 기본값 1시간 (대시보드 Authentication → Email의 OTP 만료 3600초) |
| A4 건너뛰기 | 없음 | "나중에 등록할게요" | 기기가 아직 없는 보호자 |
| A5 기기 확인·관계·가족 초대 | "anbu-005 기기를 찾았어요", 펌웨어 버전, 어르신과의 관계, 가족 초대 | "anbu-005 QR을 읽었어요"만 보이고 관계·초대는 뺌. 직접 입력이면 기기 번호와 등록 코드를 받음 | I3 6절 (등록 전에는 기기 정보를 주지 않음, 서버에 관계·초대가 없음) |
| A5 버튼 | "다음" | "기기 등록하기" | 누르면 등록 코드를 써서 바로 등록됨 (뒤로 돌아오지 않음) |
| A5 내 이름 | "앱에 보일 내 이름" | "앱에 보일 내 이름 (선택)" + 별칭 안내 | 비워 두면 바꾸지 않음 |
| A6 와이파이 | 기기와 연결됨 → 목록(A6) → 비밀번호·틀림(A6-2) | 같음. 그 앞에 연결 안내(콘센트, "기기와 연결하기")와 붙는 중·결과 화면, 붙지 못하면 직접 연결 안내를 둠. 이름을 직접 넣으면 5G 안내를 더 보임 | 기기 HTTP API, `hardware/README.md` "Wi-Fi 설정" |
| A7 녹음 | 녹음 중 화면만 | 녹음 → 들어 보기 → 저장. 설명 앞에 가구 별칭 | 저장하기 전에 확인, 가구가 여럿인 보호자 |
| C4 가족 음성 | "기기에 저장됨", 버전 메모 | 둘 다 뺌 | I3 8절 (기기가 받았는지 서버가 모름, 메모 없음) |
| C5 알림 | "알림 받기"·"밤에도 소리로 받기" 스위치 | 폰의 알림 상태(켜짐·꺼짐)를 보이고 A3과 같은 화면(허용·소리·배터리·시험 알림)을 엶. 밤 소리는 뺌 | `B6_푸시.md` (서버에 알림 끄기·밤 소리 설정이 없음) |
| C5 내 정보 | 없음 | 이름·연락처를 고치는 화면을 더함 | I3 6절 `update_my_profile`·`update_my_phone` |
| C5 글자 크기 | 기타 카드 맨 위 "글자 크기 · 크게" | 같음. 누르면 A0를 뒤로 가기 막대와 "이 크기로 저장"으로 연다 | |
| 전화 걸기 | 바로 전화 | 처음 한 번 어르신 번호를 받아 이 폰에만 저장 | I3 10절 1번 (어르신 번호는 서버에 두지 않음) |
| 방문 결과 | 없음 | B5·B6·B8에 카드로 보임 | I3 5절 `visit_results` |
| A8 등록 완료 | 기기 연결·첫 소식·가족 음성·알림 모두 완료 | 기기의 첫 소식이 와야 "등록을 마쳤어요". 줄은 기기 등록·기기 소식·알림 받기(켜짐/꺼짐). 가족 음성 줄은 없음 | 받지 않은 것을 받았다고 하지 않음 |
| A8 지켜보는 순서 | "가족 목소리로 3번 여쭘", "시간 기준은 … 바뀔 수 있어요" | "목소리로 3번 여쭘", 앞에 "기관 표시는 담당자가 연결된 뒤부터예요" | 4칸에 넣으면 줄이 어색하게 바뀜, 담당자가 없는 가구 |
| B1 음성 보내기 버튼 | 높이 44, 15 SemiBold, 모서리 10 | 옆 "전화 걸기"와 같은 크기(44, 14 Medium, 모서리 8) | 한 줄의 두 버튼을 같은 모양으로 |
| B11 전달 기록 "재생 시작" | 시각과 함께 한 줄 | 뺌. "기기가 받음" 줄에 "띵동 소리 뒤 바로 틀어요" | 서버에 재생 시작 시각이 없음 (F12 약속 `voice_pushes`) |
| B11 하단 탭 | 있음 | 없음. B10처럼 홈 위에 열고 "홈으로"로 돌아감 | 녹음에서 이어지는 한 흐름 |
| C5 생활 시간 줄 | "23:00~06:30 · 8시간" | 같음. 외출 중이면 아래 줄에 파란 "외출 중". 글자를 키워 한 줄에 들어가지 않으면 요약을 이름 아래로 내림 | 한 줄에 이어 쓰면 "외출 중"이 글자 중간에서 쪼개짐 |
| C6 시각 고르기 | 없음 | 10분 단위 바퀴(시·분). "날짜 고르기"는 날짜·시·분 바퀴, 글은 한국어 | Figma에 고르는 화면이 없음, 앱에 한국어 달력이 없음 |
| C6 외출 스위치 | 44×24 | 앱 테마의 Material 스위치(52×32). 줄 어디를 눌러도 켜고 끔 | 누르는 곳을 넓게 |
| C6 외출 처음 켤 때 | "3일"이 골라진 예 | "오늘 저녁까지"가 골라짐 | 확인을 오래 쉬지 않게 가장 짧은 것 |
| C6 확인 시작·빠른 선택 | 높이 44 / 30 | 모양은 그대로, 누르는 곳은 48 | Android 접근성 48dp |
| C6 값 검사·서버 없음 | 없음 | 주무시는 시간이 3~14시간이 아니면 빨간 글로 까닭을 보이고 저장하지 않음. 서버에 아직 없으면 기본값을 읽기 전용으로 | B14 검사와 같게, 앱이 서버보다 먼저 나간 경우 |
| B13 외출 줄 | 정상 홈 | 정상·확인 중·끊김 홈. 알림·비상 홈에는 없음 | 알림 중에는 처리할 일이 먼저 |
| C2 밤 띠 범례 | "밤 22~7시" | "주무시는 시간 22~7시" (가구 값, 정시가 아니면 "23:00~06:30") | C6과 같은 말 |

시스템 글자 크기를 2배로 키워도 넘치지 않는지 `test/large_text_test.dart`가 확인한다. 위쪽 안내는 `test/notice_test.dart`가 확인한다.

## 글꼴

디자인 글꼴은 Pretendard다. 글꼴 파일은 아직 넣지 않았다 (지금은 기기 기본 글꼴로 보인다).
`assets/fonts/`에 Pretendard Regular·Medium·SemiBold·Bold를 넣고 `pubspec.yaml`의 `fonts:`에 등록하면 테마(`AppText.fontFamily`)가 그대로 쓴다.
