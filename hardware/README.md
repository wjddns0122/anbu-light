# 하드웨어·케이스·PPT (노정운)

## 문서

| 문서 | 내용 |
|---|---|
| [배선.md](배선.md) | 연결표, 점검 결과, **11.29 발화 사고 기록과 재발 방지**, 남은 일 |
| [test/README.md](test/README.md) | 부품 하나씩 점검하는 순서와 업로드 방법 |
| [firmware/anbu_light/](firmware/anbu_light/anbu_light.ino) | 합친 펌웨어 (`fw 0.8.0`, 버전은 [version.h](firmware/anbu_light/version.h)). 맨 위 주석에 LED·버튼·시리얼 명령·알림 음성 규칙. Wi-Fi 설정은 [wifi_setup.h](firmware/anbu_light/wifi_setup.h), 가족 음성은 [family_voice.h](firmware/anbu_light/family_voice.h). 올리는 방법은 아래 "펌웨어 올리기" |
| [데이터_약속.md](데이터_약속.md) | 기기 → 서버 원본 기록 형식, Mac 수집 방법 |
| [share_ai/](share_ai/README.md) | AI·백엔드 담당에게 넘긴 API 명세·샘플·시험 스크립트 |
| [cloud/](cloud/README.md) | Supabase 시험 수신 (함수, 표) |
| [collector/receive.py](collector/receive.py) | Mac 수신기 |

`firmware/anbu_light/secrets.h`는 저장소에 없다. `secrets.example.h`를 복사해 만들고, Wi-Fi 비밀번호는 `python3 hardware/set_wifi_password.py`로 넣는다. `collector/data/`(실제 수집 기록)도 올리지 않는다. 음성 파일 `voice.h`도 저장소에 없다 (가족 음성이 들어갈 파일). 컴파일 전에 `python3 hardware/firmware/anbu_light/make_voice.py`로 만든다 (Mac, ffmpeg 필요).

## 할 일 (PRD 6.1)

| ID | 할 일 | 끝 | 필요한 것 |
|---|---|---|---|
| H2 | 클라우드 HTTPS 전송 실기 확인 | 12.03 | |
| H5 | 시험 모드 끄기, 시각 동기화로 야간 판정 | 12.07 | `fw 0.5.0`부터 기본이 실제 모드 (12.24). 시험은 `-DANBU_TEST_MODE=1` |
| H6 | 2대째 조립 | 12.10 | LED 링·쉴드 확보 (예산 550원 남음 → 운영본부 협의) |
| H3 | 서버 성공 응답 뒤에만 "알림을 보냈어요" | 12.17 | `fw 0.5.0` (12.24). `notified=false` 경로는 1호기 실기 확인, `true` 경로는 가구 등록(F10) 뒤 확인 |
| H4 | 서버의 알림 종료 명령으로 기기 상태 해제 | 12.17 | `fw 0.5.0` (12.24). 실기 확인은 가구 등록(F10) 뒤 |
| H7 | 케이스 3D 출력 | 12.14 | 아래 요구사항 |
| H8 | Wi-Fi 설정 페이지 (기기 임시 Wi-Fi) | 12.23 | 1·2호기 실기 통과 (12.24, 배선.md). 남은 시험 4·6·7·8. `fw 0.8.0`: 보호자 앱이 직접 설정하는 API (아래) |
| H9 | 가족 음성 내려받기·재생 | 12.29 | `fw 0.6.0` (12.24). 재생 경로·`voice_version` 전송 실기 통과. `fw 0.7.1`: 저장하기 전에 한 번 받아 검사해, 쓸 수 없는 음성(무음 녹음 등)이면 옛 음성을 그대로 둔다. 실제 내려받기는 가구 등록(F10)·녹음(F9) 뒤 확인 |

12.24~29에 통합 테스트 2(설치 → 음성 → 알림 전체)와 케이스에 넣은 상태의 안전 점검을 마치고 12.30에 2대로 시범 운영을 시작한다 (PRD 10장).

## 펌웨어 올리기

1. 음성 파일 만들기: `python3 hardware/firmware/anbu_light/make_voice.py` (`fw 0.5.0`에서 `sending`·`fail` 두 음성이 늘어 **다시 만들어야 컴파일된다**).
2. 기기별 `secrets.h`: 새 기기는 `python3 hardware/tools/make_secrets.py <기기 ID>` → `~/anbu-secrets/<기기 ID>/secrets.h` (저장소 밖, 토큰은 화면에 안 보임).
3. 올리기 (기본 = **실제 모드**, 시범 운영용):
   ```bash
   arduino-cli compile --fqbn esp32:esp32:esp32:PartitionScheme=huge_app,UploadSpeed=115200 --upload -p <포트> \
     --build-property "compiler.cpp.extra_flags=-I$HOME/anbu-secrets/<기기 ID>" hardware/firmware/anbu_light
   ```
   - 시험 모드는 `extra_flags`에 `-DANBU_TEST_MODE=1`을 더한다 (대기 몇 초, 시리얼 시험 명령).
   - **스케치 폴더에 `secrets.h`가 있으면 그 파일이 `-I`보다 먼저 쓰인다.** 기기별로 고르려면 스케치 폴더의 `secrets.h`를 `~/anbu-secrets/<기기 ID>/`로 옮긴다.
   - 업로드 속도는 115200. 기본 921600에서는 1호기가 `Invalid head of packet`으로 실패했다 (12.24).
   - 포트가 몇 호기인지 모르면 MAC으로 구분한다: 2호기 `38:3e:51:d4:80:64`, 1호기 `38:3e:51:d6:b4:04` (`esptool --port <포트> read-mac`).

## Wi-Fi 설정 (설치할 때, H8)

`fw 0.4.0`부터. 동작 규칙 전체는 [wifi_setup.h](firmware/anbu_light/wifi_setup.h) 맨 위 주석.

1. 기기 전원을 꽂는다. 저장된 Wi-Fi가 없으면 바로, 있는데 붙지 못하면 1분 뒤 링이 **보라**가 된다.
2. 휴대폰 Wi-Fi 목록에서 `AnbuLight-<기기 ID>`(예: `AnbuLight-anbu-001`)에 접속한다. 비밀번호는 없다.
3. 설정 페이지가 저절로 뜬다. 안 뜨면 브라우저 주소창에 `192.168.4.1`.
4. 집 Wi-Fi(2.4GHz)를 고르고 비밀번호를 넣은 뒤 "연결하기".
5. 기기가 먼저 붙어 보고 성공하면 저장한다. 10초 뒤 임시 Wi-Fi가 꺼지고 링이 초록(야간에는 꺼짐)으로 돌아간다. 실패하면 페이지에 "연결하지 못했어요"가 뜨고 이전 값은 그대로다.

- 다른 집으로 옮기거나 공유기 비밀번호가 바뀌었으면 전원을 뺐다 꽂고 1분 기다린다. 켜져 있는 동안 끊긴 것만으로는 보라가 되지 않는다 (끊김은 서버의 S5 판정이 알린다).
- 버튼으로 설정 모드를 여는 방법은 두지 않았다. 정전 직후 비상 버튼을 누르고 있는 경우와 겹치면 비상이 묻힌다.
- 저장된 값은 기기 안(NVS)에 있다. `secrets.h`의 Wi-Fi 값은 저장된 값이 없을 때만 쓴다.
- **보호자 앱 (A6, `fw 0.8.0`부터):** 앱이 위 2~4를 대신한다. 앱이 임시 Wi-Fi에 직접 붙어(Android 10 이상, 연결 확인 창 한 번) 아래 API로 목록을 받고 값을 보낸다. Android 10 미만이거나 앱이 붙지 못하면 앱이 위 2~4 안내를 보인다.

  | 요청 | 응답 |
  |---|---|
  | `GET /api/info` | `{"device_id","fw","state","reason"}` |
  | `GET /api/networks` (`?rescan=1`이면 새로 찾기) | `{"scanning":bool,"networks":[{"ssid","rssi","open"}]}` 센 순서, 20개까지 |
  | `POST /api/wifi` (폼 `ssid`, `pass`) | 202 `{"state":"trying"}` / 400 `invalid_ssid`·`invalid_password` / 409 `busy` |
  | `GET /api/status` | `{"state":"idle·trying·ok·fail","reason"}`. `reason`은 실패일 때 끊긴 이유 (15·202 비밀번호, 201 못 찾음) |
- 임시 Wi-Fi에는 비밀번호가 없다. 근처 사람이 다른 Wi-Fi를 넣을 수는 있지만, 서버 전송은 인증서로 확인하므로 기록을 빼 가지는 못하고 끊기면 S5가 알린다.

### 실기 시험 (시리얼 115200을 보면서)

| # | 할 일 | 통과 기준 |
|---|---|---|
| 1 | 업로드 후 그대로 둔다 (`secrets.h` Wi-Fi가 맞는 곳) | `uplink wifi=1`, `uplink code=200`. 보라가 되지 않음 |
| 2 | 시험 명령 `w` | 보라, `event=wifi_setup`, 휴대폰에 `AnbuLight-<기기 ID>`가 보임 |
| 3 | 휴대폰으로 접속 | 설정 페이지가 저절로 뜨거나 `192.168.4.1`로 열림. 주변 Wi-Fi 목록이 보임 |
| 4 | 틀린 비밀번호로 "연결하기" | 약 20초 뒤 "연결하지 못했어요", `event=wifi_try_failed`, 보라 유지 |
| 5 | 맞는 비밀번호로 "연결하기" | `event=wifi_saved`, 10초 뒤 `event=wifi_setup_done`, 초록, `uplink code=200` |
| 6 | 전원을 뺐다 꽂기 | 저장값으로 바로 붙음 (보라 안 됨) |
| 7 | 휴대폰 핫스팟(2.4GHz)을 5번처럼 저장 → 핫스팟 끄고 기기 다시 켜기 → 1분 뒤 핫스팟 켜기 | 1분 뒤 보라 (`wifi_setup` 값 3), 핫스팟을 켜면 약 2분 안에 초록. 끝나면 `w`로 집 Wi-Fi를 다시 넣는다 |
| 8 | 보라 상태에서 버튼 3초 | 빨강(비상)이 그대로 동작, 연결된 뒤 `emergency` 기록 전송 |

## 케이스 요구사항 (초안)

- 넣을 것: ESP32 + 확장 쉴드, PIR(렌즈가 방 쪽), SHT31, 60mm 버튼(윗면, 누르기 쉬운 곳), LED 링 16구(멀리서 보이게), 앰프 + 3W 스피커(구멍), 마이크로 USB 케이블 출구.
- SHT31은 ESP32 열에서 떨어뜨리고 바깥 공기가 닿게 구멍을 낸다. 케이스 안 온도를 재면 고온·저온 판정이 틀린다.
- 5V가 드러나지 않게 한다. 납땜부는 케이스에 넣기 전 멀티미터로 5V–GND 확인 (배선.md 재발 방지).
- 쉴드의 점퍼(`V–5V`)와 USB 포트에 손이 닿게 하거나, 뚜껑을 열 수 있게 한다.
- 3D 프린터와 필라멘트: 계획서 예산의 필라멘트(20,000원)는 구매목록에서 빠졌다. 학교 장비·재료 사용 가능 여부를 확인한다.
- PIR은 정면으로 다가오는 움직임에 둔감하다. 사람이 옆으로 지나가는 방향(거실 통로 옆)을 보게 둔다.
- 실물 치수는 부품을 직접 재서 적는다 (상품 페이지 치수와 다를 수 있다). 참고 치수: 링 바깥 44.5 mm, PIR 기판 32×24 mm·렌즈 23 mm, SHT31 19×16 mm. 버튼 장착 구멍은 캘리퍼로 실측.

## PPT

| 발표 | 날짜 | 넣을 것 |
|---|---|---|
| 중간발표 | 12.30 | 문제와 근거(research/요약.md), 확인 흐름(PRD 5장), 기기 동작 시연, 진행 상황, 차별점·정량 효과·B2G 논리(피드백 4~6번) |
| 최종 발표 + A0 패널 | 1.18 | 시범 운영 결과(PRD 11장 지표), 시연 영상, 비용(research/05), 정책 제안 |

수치는 [research/요약.md](../research/요약.md)의 "넣기 전에 확인" 표를 따른다 (80% → 66.1%, 3.8만 원 → 76,065원).

## 참고

[docs/참고자료.md](../docs/참고자료.md)의 "하드웨어·케이스·PPT" 절.
