# 안부등 보호자 앱 (Flutter, Android)

담당: 김용현. 디자인 기준: Figma "R2 shadcn 차트 · 전체 화면" 페이지의 A0~A8, B1~B9, C1~C5.

글자 크기(F13, 화면 A0)는 처음 켤 때 로그인 전에 한 번 묻는다 (보통 1.0 · 크게 1.15 · 아주 크게 1.3). 고른 배율을 휴대폰의 글자 크기에 곱해 앱 전체(`MaterialApp.builder`의 `TextSizeScope`)에 적용하고, 2배에서 멈춘다. 고른 값은 이 폰에만 둔다(`SharedPreferences`). 설정 → 글자 크기에서 바꾼다. 시험은 "보통"을 고른 것으로 친다.

로그인(F2)은 Supabase Auth 이메일 6자리 코드로, 알림(F4: 목록·상세·확인·방문 요청·닫기·처리 완료)은 I3의 `alerts`·`alert_actions`·`device_status`·`hourly_activity`와 함수로 연결했다 (`features/alerts/data/supabase_alert_repository.dart`, 서버 값 → 화면 글자는 `alert_presenter.dart`). 홈(F3)은 `household_status`·`hourly_activity`·`device_status`로 연결했다 (`features/home/data/supabase_home_repository.dart`, `home_presenter.dart`). 가구를 고르지 않았으면 가장 급한 가구(`status_rank` 순서)를 보이고, 연결된 가구가 없으면 "연결된 가구가 없어요"를 보인다. 로그인해 있는 동안 홈·알림·활동은 1분마다, 앱으로 돌아올 때, 푸시를 눌러 열 때, 알림을 처리한 뒤 서버에서 다시 읽는다. 켜져 있는 동안 푸시가 와도 바로 다시 읽는다. 다시 읽기가 실패하면 받아 둔 화면을 두고 옛 값일 수 있다고 알린다. 판정값(무동작 8시간, 3번 여쭤봄, 15℃·33℃)은 I3 7절대로 앱 상수다. 활동(F8)은 `hourly_activity`·`alerts`·`device_status`로 연결했다 (`features/activity/data/supabase_activity_repository.dart`, `activity_presenter.dart`). 기록이 없는 시간은 0이 아니라 빈 칸으로 보이고(I3 7절), 서버가 시험 모드 기록을 집계에서 빼므로 시험 모드 기기는 0회 대신 "시험 모드라 … 넣지 않았어요"를 보인다. 알림 이유는 지난 30일의 시험이 아닌 알림만 센다. 개발용 화면과 시험은 기능마다 `data/mock_*_repository.dart`의 가짜 데이터를 쓴다. 기기 등록(F10)은 `register_device`로 연결했다 (`features/device_registration/data/supabase_registration_repository.dart`). 카메라(`mobile_scanner`)로 QR을 읽거나 번호와 등록 코드를 직접 넣는다. 카메라가 없는 곳(시험, Chrome)은 카메라 칸을 누르면 개발용 QR을 읽은 것으로 친다. 이미 가구가 있으면 로그인 뒤 등록을 건너뛴다. 등록 코드는 화면·경로·로그에 남기지 않는다. 푸시(F5)는 FCM으로 받는다. 가족 음성(F9)은 폰에서 16 kHz 모노 WAV로 녹음해(`record`) Storage 버킷 `voice`에 올리고 `add_voice_message`로 남긴다 (`features/voice/data/supabase_voice_repository.dart`). 폰이 16 kHz를 주지 않으면 44.1 kHz로 녹음해 앱에서 바꾼다. 녹음한 소리는 저장하기 전까지 메모리에만 있고 파일로 남기지 않는다. 카메라처럼 마이크·스피커도 시험과 Chrome에서는 가짜를 쓴다.
와이파이 설정(A6)은 앱이 `WifiNetworkSpecifier`(Android 10 이상)로 기기의 설정용 AP에 붙어 기기의 HTTP API(`http://192.168.4.1/api/...`)로 집 와이파이를 보낸다 (`features/device_registration/data/platform_device_wifi_client.dart`, `MainActivity.kt`). 붙지 못하거나 낮은 버전이면 휴대폰 설정으로 직접 연결하는 안내를 보인다. 시험과 Chrome은 가짜 기기를 쓴다.
음성 바로 보내기(F12, 서버 B13·기기 H13)는 홈 "음성 보내기" → 녹음(B10, 최대 30초) → Storage 버킷 `voice-push`의 `<가구 id>/<uuid>.wav`에 올리고 `send_voice_push`로 보낸 뒤, 전달 상태(B11)에서 `voice_pushes` 행을 1초마다 최대 2분 동안 다시 읽어 보냄·기기가 받음·재생 끝·들으셨어요를 보인다 (`features/voice_push/`). 기기는 고정 크기로 트므로 가장 큰 소리를 0.9 FS(29491)로 맞춰 올린다. 한국 시간 22~7시에 보내면 B12에서 "아침 7시에 틀기"(기본)와 "지금 바로 틀기"를 고른다. 같은 녹음을 다시 보내면 같은 파일 이름을 써서 기기가 두 번 틀지 않는다. 받는 가구는 홈에서 누른 가구로 고정한다(여러 집을 맡으면 홈의 가구가 1분마다 바뀔 수 있다). 세 번 받았거나 24시간이 지났는데 재생 소식이 없으면 "재생했는지 확인하지 못했어요"로 보인다. 전달 상태는 보낸 직후에만 볼 수 있고, 나간 뒤 다시 여는 화면은 아직 없다. 서버(`be/voice-push`)가 배포되기 전에는 "아직 준비 중인 기능이에요"가 뜬다.
아직 연결하지 않은 버튼은 누르면 "아직 준비 중인 기능이에요"가 뜬다 (`notReady(` 로 찾는다). 119 전화는 실제 전화 앱을 연다. "위급하면 119"는 위급할 때만 보인다 (팀장 결정 12.24): 진행 중인 알림의 상세(B5·온도·끊김)와 알림 상태의 홈은 화면 아래에 띠를 고정하고, 비상(B6 상세, B9 홈)은 띠 대신 큰 "119에 전화하기" 버튼이 먼저 있다. 상세나 홈을 읽지 못했으면 비상일 수 있으므로 띠를 보인다. 로그인·등록·정상 홈·목록·활동·설정에는 두지 않는다.
짧은 안내(저장했어요, 실패 까닭, 마이크 권한 등)는 화면 위쪽, 상태 표시줄 바로 아래에 띄운다 (`showAppMessage` → `core/widgets/app_notice.dart`). 119 띠를 위급할 때만 두면서 화면 맨 아래가 주 버튼 자리가 되었고, 아래에 뜨는 SnackBar는 그 버튼을 가려 누를 수 없게 했기 때문이다. 안내는 다 뜬 뒤 4초가 지나면 저절로 닫히고, 누르거나 위로 밀어도 닫힌다. 새 안내가 오면 앞의 것을 바로 바꾸고, 화면을 옮겨도 남는다. "설정 열기" 같은 버튼을 하나 둘 수 있다. 비상 화면에서 글자가 1.5배보다 크면 119 버튼이 맨 위에 오므로, 그 화면의 실패 안내만 아래쪽에 띄운다 (`atBottom`). 떠 있는 동안 위쪽의 뒤로 가기를 가릴 수 있다 (누르면 닫힌다). 화면 읽기는 뜰 때 읽어 준다.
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
- CI는 APK를 만들지 않으므로 이 파일을 쓰지 않는다. 푸시를 켠 APK는 이 파일을 둔 컴퓨터에서 빌드한다.
- **서비스 계정 키(비공개 키 JSON)는 앱에 넣지 않는다.** 서버(Supabase secrets)에만 둔다.
- 로그인해 있는 동안 토큰을 `register_push_token`으로 등록하고(바뀐 토큰도), 로그아웃 전에 `unregister_push_token`으로 해제한다. 등록이 실패해도 앱은 막지 않고 다음에 열 때 다시 등록한다.
- 알림 채널 `anbu_alerts`(중요도 높음)를 앱이 만든다. 앱이 켜져 있을 때 온 푸시는 `flutter_local_notifications`로 띄운다. 로그인해 있으면 알림을 눌렀을 때 `data.alert_id`의 알림 상세(F4)를 연다.
- A3 "알림 허용하고 계속"이 Android 13 이상의 알림 권한을 묻는다.
- 서버 없이 폰이 받는지 보기: 디버그 빌드의 화면 목록(`/dev`) → "푸시 토큰 복사" → Firebase 콘솔 → Messaging → 새 캠페인(알림) → "테스트 메시지 전송"에 토큰을 넣는다. 이 메시지에는 `alert_id`가 없어 눌러도 상세는 열리지 않는다.

## 개발 참고

- 저장소 경로에 한글이 있으면(`C:\Users\김용현\...`) `flutter analyze`의 분석 서버가 멈춘다. `subst A: <저장소 경로>`로 영문 드라이브를 만들어 그 안에서 돌린다.
- CI는 APK를 만들지 않는다 (analyze·test만). 폰에 설치해 볼 APK는 `flutter build apk --debug --dart-define-from-file=config/supabase.json`으로 직접 빌드한다. 설정 파일을 빼면 가짜 로그인으로 빌드된다.
- 디버그 빌드에서 첫 화면(A1)의 로고를 길게 누르면 **화면 목록(`/dev`)**이 열린다. 화면을 바로 열고, 홈 상태(정상·확인 중·끊김·알림·비상)를 바꿔 볼 수 있다. B4 푸시 알림은 여기서만 본다.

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
    calls(어르신께 전화) text_size(F13 글자 크기, A0)
    auth(F2) onboarding(F5) device_registration(F10) home(F3)
    push(F5) alerts(F4) activity(F8) voice(F9) voice_push(F12) settings dev
assets/icons/     Figma icon/* (lucide) SVG
assets/brand/     로고 "집 + 빛" SVG (Figma 로고 시안 3). 앱 아이콘은 android/app/src/main/res의 같은 그림
                  (8 이상 벡터, 7 이하 PNG는 tool/make_launcher_icons.py). 알림 작은 아이콘은 흰 집(ic_stat_notify)
test/             로그인(F2), 푸시(F5), 알림 서버 연결(F4), 홈 서버 연결(F3), 기기 등록(F10), 가족 음성(F9), 음성 바로 보내기(F12), 전화·설정·방문 결과, 화면 이동, 알림 처리(F4), 위급할 때만 119(F7), 글자 2배·글자 크기(F13), 위쪽 안내, 상태 용어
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
| A3 채널·배터리 설명 | "중요 알림 채널 · 소리·진동, 잠금 화면에 바로 표시", "앱이 꺼져 있어도 알림을 받아요" | "중요 알림 소리 · "어르신 알림"이 소리로 와요", "빼 두면 알림이 늦지 않게 와요" | 휴대폰 설정에 보이는 채널 이름을 적음. 앱은 소리만 확인하고, 예외로 두지 않아도 알림은 옴 |
| B6·B9 119 버튼 | 요약 카드 아래 | 같음. 글자가 1.5배보다 크면 요약 카드 위 | 큰 글자에서 첫 화면 밖으로 밀림 |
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
| B1 "음성 보내기" | 정상 홈 | 정상 홈에만 둠 (확인 중·끊김·알림 홈에는 없음) | 기기가 확인 질문·알림 중에는 음성을 틀지 않고, 끊긴 기기는 받지 못함 |
| B10 "다 녹음했어요" 배지 테두리 | red/200 | Figma 값 그대로 | 녹음 중 배지에서 남은 값으로 보여 Figma에서 확인 필요 |
| B11 하단 탭 | 있음 | 없음. B10처럼 홈 위에 열고 "홈으로"로 돌아감 | 녹음에서 이어지는 한 흐름 |

시스템 글자 크기를 2배로 키워도 넘치지 않는지 `test/large_text_test.dart`가 확인한다. 위쪽 안내는 `test/notice_test.dart`가 확인한다.

## 글꼴

디자인 글꼴은 Pretendard다. 글꼴 파일은 아직 넣지 않았다 (지금은 기기 기본 글꼴로 보인다).
`assets/fonts/`에 Pretendard Regular·Medium·SemiBold·Bold를 넣고 `pubspec.yaml`의 `fonts:`에 등록하면 테마(`AppText.fontFamily`)가 그대로 쓴다.
