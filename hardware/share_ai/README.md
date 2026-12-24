# 안부등 기기 ↔ 서버 API와 학습 데이터 (AI·API 담당자용)

기준: 펌웨어 `fw 0.3.0`, 2026.12.01. 이 문서는 **지금 기기가 실제로 하는 동작**을 적은 것이다. 바꾸고 싶은 것은 하드웨어 담당과 함께 정한다.

## 1. 지금 상태

| 항목 | 상태 |
|---|---|
| 기기 → Mac 수신기 (같은 Wi-Fi, HTTP) | 2026.11.30 동작 확인. boot·env·확인 요청 기록 수신 |
| 움직임·버튼 기록의 전송 | 코드에 있음, 수신은 **미확인** |
| 클라우드 시험 수신 (Supabase, 서울) | `https://qkhalzavocecwtvshxgq.supabase.co/functions/v1/ingest` — 샘플 전송 통과, 실제 기기(fw 0.3.0) 전송·저장 확인 (2026.12.01, 상태 이벤트만) |
| 알림 (보호자·기관에 전달) | **없음.** 기기가 "알림을 보냈어요"라고 말해도 아무에게도 가지 않는다 |
| 서버 → 기기 명령·설정 | **없음.** 기기는 응답 본문을 읽지 않는다 |
| 학습에 쓸 실제 데이터 | **없음.** 지금 있는 것은 시험 모드 기록뿐 |

## 2. 파일

| 파일 | 내용 |
|---|---|
| `openapi.yaml` | 요청·응답 규격 (OpenAPI 3.0) |
| `sample_request.json` | 요청 본문 예 (**지어낸 값**) |
| `sample_records.jsonl` | 서버가 저장한 모습의 예 (**지어낸 값**) |
| `send_sample.py` | 기기 없이 서버를 시험하는 전송 스크립트 |
| `receive_example.py` | 참고 구현 (지금 Mac에서 쓰는 수신기, zip에만 포함) |

## 3. 빠른 시험

터미널 1 (참고 수신기):

```bash
DEVICE_TOKEN=local-test-token python3 receive_example.py --data ./data
```

터미널 2:

```bash
DEVICE_TOKEN=local-test-token python3 send_sample.py http://127.0.0.1:8787/ingest
```

새로 만든 서버도 `send_sample.py`의 4개 항목이 모두 `OK`면 기기를 받을 준비가 된 것이다.

클라우드 시험은 같은 스크립트에 위 클라우드 주소와 담당자용 토큰을 넣는다. 토큰은 따로 발급받는다. 클라우드 응답 본문에는 `rejected`(형식이 틀려 따로 보관한 개수)가 더 있고, DB 오류는 500이다. 형식이 틀린 기록이 섞여도 200을 준다.

클라우드 데이터는 Supabase `records` 표에 있다 (원문은 `data` 열). 열람 권한이나 내보낸 파일은 팀장에게 요청한다.

## 4. API

### `POST /ingest`

| 헤더 | 값 |
|---|---|
| `Content-Type` | `application/json` |
| `X-Device-Token` | 기기별 비밀 토큰 |

```json
{
  "device_id": "anbu-001",
  "boot_id": 1992663558,
  "fw": "0.2.0",
  "test_mode": true,
  "dropped": 0,
  "records": [
    { "seq": 1, "uptime_ms": 812, "t_ms": 1795993076293, "type": "event", "name": "boot", "value": 1 }
  ]
}
```

| 필드 | 형 | 뜻 |
|---|---|---|
| `device_id` | 문자열, `[A-Za-z0-9_-]{1,32}` | 기기 이름 |
| `boot_id` | 정수 (0 ~ 2³¹-1) | 전원을 켤 때마다 새 무작위 값 |
| `fw` | 문자열 | 펌웨어 버전 |
| `test_mode` | 불 | `true`면 대기 시간이 몇 초인 시험 모드 |
| `dropped` | 정수 | 이번 부팅에서 대기열이 넘쳐 버린 누적 개수 |
| `records` | 배열, 1~60개 | 아래 5장 |

### 응답

| 코드 | 본문 (참고 수신기) | 기기 동작 |
|---|---|---|
| **200** | `{"saved": 3, "duplicated": 0}` (Supabase 수신은 아래 I2 필드도 준다) | 보낸 기록을 지운다 |
| 400 | `{"error": "..."}` 형식 오류 | 같은 묶음을 계속 다시 보냄 |
| 401 | `{"error": "token"}` | 〃 |
| 404 | `{"error": "not found"}` | 〃 |
| 413 | `{"error": "size"}` (64KB 초과) | 〃 |

**서버를 만들 때 꼭 지킬 것**

1. 성공은 **정확히 200**. 201·204는 기기가 실패로 본다.
2. **중복 제거 열쇠 `(device_id, boot_id, seq)`.** 응답이 끊기면 같은 기록이 다시 온다. 이미 있는 기록이어도 200을 준다.
3. 다시 온 기록의 `t_ms`는 처음과 몇 ms 다를 수 있다. 열쇠에 넣지 않는다.
4. 기록 하나가 잘못됐다고 묶음 전체를 400으로 거절하면 **그 뒤의 모든 전송이 막힌다.** 새 서버는 잘못된 기록을 따로 보관하고 200을 주는 편이 안전하다 (참고 수신기는 아직 400을 준다).
5. 모르는 `type`·`name`·필드가 와도 저장한다.

**I2 응답 (Supabase 수신, 2026.12.17부터)**

200 본문에 `alerts`·`commands`·`voice`가 더해진다. 모양은 [openapi.yaml](openapi.yaml)의 `IngestResponse`, 규칙은 [I2 응답 제안](../../software/backend/docs/I2_응답_제안.md)이다. 지금 펌웨어는 본문을 읽지 않고 모르는 필드를 무시하므로 동작은 그대로다.

```json
{ "saved": 3, "duplicated": 0, "rejected": 0,
  "alerts": [{ "seq": 41, "alert_id": "8b3e0c2a-…", "notified": true }],
  "commands": [{ "type": "alert_closed", "boot_id": 7, "seq": 41 }],
  "voice": null }
```

- `alerts[].notified`: 서버가 알림을 만들었고 그 가구에 보호자가 1명 이상 있으면 `true`. 푸시 성공은 넣지 않는다. `true`일 때만 "알림을 보냈어요"를 말한다.
- `commands`의 `alert_closed`: 보호자·담당자가 알림을 닫았다. 기기는 알림 상태이고 명령의 `seq`가 마지막으로 남긴 `emergency`·`check_no_response`의 `seq`와 같거나 크면 알림 상태를 풀고 `alert_closed` 기록(`value` 1, USB 시험 명령은 0)을 남긴다. 기기에서 직접 취소하지 못하는 것(PRD S3)은 그대로다.
- `voice`: B8 전까지 `null`. 그 뒤에는 기기가 묶음에 `voice_version`을 넣고, 서버는 더 새 버전이 있을 때만 준다.

### 전송 시점

- 약 10초마다 밀린 것을 보낸다. 60개가 쌓이면 바로 보낸다.
- 연결 제한 8초, 응답 제한 10초 (펌웨어 `uplink.h`). 실패하면 약 10초 뒤 다시.
- 못 보낸 기록은 **RAM에만** 최대 2000개. 넘치면 오래된 것부터 버리고, **전원이 꺼지면 모두 사라진다.** I2에서 넘칠 때 온습도·움직임 기록부터 버리고 사건 기록(`event`)은 버리지 않기로 정했다 (펌웨어 변경 필요).
- 온습도가 1분마다 생기므로 기기 1대가 **하루 약 1,440회 이상** 요청한다 (이론상 최대 약 8,640회). 요금제 계산에 반영할 것.

### `GET`·`POST /voice-push` (음성 바로 보내기, F11, 2026-12-24)

보호자가 앱에서 보낸 음성을 기기가 받자마자 튼다. Supabase 수신에만 있다 (참고 수신기에는 없다). 주소는 `CLOUD_URL`의 끝 `ingest`를 `voice-push`로 바꾼 것이고, 헤더 `X-Device-Token`은 `/ingest`와 같다. 모양은 [openapi.yaml](openapi.yaml)의 `/voice-push`, 서버 규칙은 [F11 음성 바로 보내기](../../software/backend/docs/F11_음성_바로_보내기.md)다.

| 요청 | 응답 |
|---|---|
| `GET /voice-push?device_id=<id>&wait=25` (롱 폴링, HTTP 제한 35초) | 200 `{"id": "…", "url": "<5분 서명 주소>", "duration_ms": 12000}` → 띵동 뒤 받으면서 튼다. 204(본문 없음) → 바로 다시 연다 |
| `POST /voice-push` `{"device_id": "…", "id": "…", "event": "played"}` (`heard`·`failed`도 같다) | 200 `{"ok": true}` (여러 번 보내도 같다), 없는 id 404 |

- 토큰 없음·틀린 토큰·없는 기기는 `/ingest`처럼 모두 401 `{"error": "token"}`이다.
- 받은 음성에 120초 안에 `played`·`failed`가 없으면 서버가 다시 준다 (3번까지). `failed`는 세 번째일 때만 실패로 남는다.

## 5. 기록 종류

공통: `seq`(부팅마다 1부터 증가), `uptime_ms`(부팅 후 ms), `t_ms`(UTC epoch ms, 시각을 못 맞췄으면 `null`), `type`.

| type | 생기는 때 | 필드 |
|---|---|---|
| `motion` | 부팅 60초 예열 뒤, 센서 출력이 바뀔 때 | `value` 1 감지 / 0 해제 |
| `button` | 버튼을 누를 때, 뗄 때 (30ms 떨림 제거) | `value` 1 눌림 / 0 뗌 |
| `env` | 1분마다 | `temp_c`(℃), `humidity`(%), `simulated`(흉내 온도 여부) |
| `event` | 상태가 바뀔 때 | `name`, `value` |

### `event.name`

| name | 뜻 | value |
|---|---|---|
| `boot` | 전원 켜짐 | 시험 모드 1, 실제 0 |
| `pir_ready` | 동작 센서 예열 끝 | |
| `check_started` | 무동작이라 확인 시작 | |
| `check_ask` | "버튼을 눌러 주세요" 질문 | 몇 번째 (1~3) |
| `check_ok` | 질문 중 버튼 응답 | |
| `check_no_response` | **무응답** (알림이 필요한 상태) | |
| `check_ok_late` | 무응답 판정 뒤 버튼 응답 | |
| `emergency` | **버튼 3초 비상** (알림이 필요한 상태) | |
| `button` | 평상시 짧게 누름 | |
| `button_ignored_emergency` | 비상 중 짧게 누름 (무시) | |
| `temp_high` / `temp_low` | 33℃ 이상 / 15℃ 이하 지속 | |
| `temp_normal` | 정상 온도 복귀 | |
| `alert_closed` | 알림 종료. 지금은 USB 시험 명령으로만 생긴다 | |
| `night` | 야간 시작 1 / 끝 0 (실제 모드, 22~07시) | 1 / 0 |
| `sht31_error` | 온습도 센서 읽기 실패 | |

`type: "button"`(원본 눌림·뗌)과 `name: "button"`(판정된 짧게 누름)은 다르다.

### 판정값 (임시, 인터뷰·시범 운영으로 바꿀 값)

| 값 | 시험 모드 | 실제 모드 |
|---|---|---|
| 무동작 기준 | 30초 | 8시간 |
| 질문 간격 (3회) | 15초 | 5분 |
| 고온·저온 지속 | 10초 | 30분 |
| 온습도 판정 주기 | 5초 | 60초 |
| 야간 무동작 판정 | 자동 전환 없음 | 22~07시 제외 |

## 6. 학습 데이터

### 저장 형식 (JSON Lines, 한 줄에 기록 하나)

참고 수신기는 기록에 `device_id`, `boot_id`, `test_mode`, `fw`, `received_at`(서버 수신 시각)을 붙여 `<기기>-<받은 날짜>.jsonl`로 저장한다. 파일 날짜는 **받은 날**이라 발생한 날과 다를 수 있다.

### 전처리

```python
import json, pathlib
import pandas as pd

rows = [json.loads(line) for p in pathlib.Path("data").glob("*.jsonl")
        for line in p.read_text(encoding="utf-8").splitlines()]
df = pd.DataFrame(rows).drop_duplicates(["device_id", "boot_id", "seq"])

df = df[~df["test_mode"]]                      # 시험 모드 제외
if "simulated" in df:
    df = df[df["simulated"] != True]           # 흉내 온도 제외

# t_ms가 없는 기록은 같은 부팅의 (t_ms - uptime_ms)로 채운다
offset = (df["t_ms"] - df["uptime_ms"]).groupby([df["device_id"], df["boot_id"]]).transform("median")
df["t_ms"] = df["t_ms"].fillna(df["uptime_ms"] + offset)
df["time"] = pd.to_datetime(df["t_ms"], unit="ms", utc=True).dt.tz_convert("Asia/Seoul")
df = df.sort_values(["device_id", "time"])
```

지금 가진 데이터에 이 코드를 돌리면 **모두 걸러진다** (전부 시험 모드). 코드 확인은 필터를 끄고 한다.

### 알아야 할 한계

- **정답 표시(라벨)가 없다.** 외출·수면·병원·정상은 기기가 모른다. 시범 운영 때 사람이 따로 적어야 지도 학습이 가능하다.
- 사람 감지 센서(PIR) 1개라 **누가, 몇 명이, 무엇을** 했는지 알 수 없다. 움직임이 없는 것이 외출인지 이상인지 구분하지 못한다.
- `motion`의 길이는 센서 모듈의 감도·유지 시간 나사에 따라 달라진다. 수집 중에는 바꾸지 않는다.
- 데이터가 비면 "움직임 없음"이 아니라 **전원·통신 끊김**일 수 있다. 1분마다 오는 `env`(또는 `sht31_error`)로 기기가 살아 있었는지 확인한다. 전용 생존 신호는 없다.
- 팀원 시험 데이터는 어르신의 생활을 대표하지 않는다. 처음에는 규칙 기반 + 개인별 기준값이 현실적이고, 학습 모델의 성능은 실제 데이터가 쌓이기 전에는 주장할 수 없다.

## 7. 같이 정해야 할 것

`software/설계.md`(팀장 확인 대기 초안)는 지금 펌웨어와 **다르다.**

| 항목 | 지금 펌웨어 | 설계 초안 |
|---|---|---|
| 데이터 | 원본 기록 | 시간대별 요약 |
| 요청 모양 | `records[]` | `status`, `events[]`, `summary[]` |
| 주기 | 약 10초 | 사건 즉시, 생존 신호 1시간, 요약 하루 2회 |
| 응답 | 읽지 않음 | 판정값·음성 버전 내려받기 |
| 개인정보 | 동작 시각 원본 보관 | 횟수만 저장, 90일 삭제 |

정할 순서:

1. 수집 범위는 팀장이 **변화 원본**으로 정했다 (2026.11.29). 설계 초안을 여기에 맞추고 동의 문구, 보관 기간, 삭제 방법을 정할 것
2. 지금 시험 클라우드를 계속 쓸지, 주소를 바꿀지. 바꾸면 펌웨어의 **서버 인증서**도 바꿔야 하므로 도메인을 먼저 알려 줄 것
3. 토큰 발급 방법. 서버에는 토큰의 해시만 저장하는 편이 좋다
4. 알림 성공을 기기에 알려 주는 응답 형식 (성공했을 때만 "알림을 보냈어요"가 나오게)
   - **I2로 정함 (2026.12.17):** 응답의 `alerts[].notified`가 `true`일 때만 말한다 (4장 I2 응답). 펌웨어가 응답 JSON을 읽게 바꿔야 한다
5. 알림 종료를 기기에 전달하는 방법. 지금 실제 모드에서 **비상 상태는 전원을 껐다 켜야** 풀린다
   - **I2로 정함 (2026.12.17):** 보호자·담당자가 알림을 닫으면 응답의 `alert_closed` 명령으로 기기의 비상 상태가 풀린다 (4장 I2 응답). 기기는 마지막 알림 사건의 `seq`를 기억해 비교한다. 부팅 뒤 첫 온도 판정도 기록으로 남긴다 (정상이면 `temp_normal`)
6. 연결 끊김 판정 기준

## 8. 보안·개인정보

- 토큰, Wi-Fi 비밀번호, `secrets.h`는 문서·채팅·저장소에 넣지 않는다. 실제 토큰은 따로 직접 전달한다.
- 실제 수집 파일은 이 묶음에 **넣지 않았다.** 움직임 시각은 생활 패턴이 드러나는 개인정보다. 동의를 받고 별칭만 쓴다.
- 지금 Mac 수신은 암호화 없는 HTTP다. 믿을 수 있는 Wi-Fi에서만 쓴다.
