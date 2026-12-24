# 안부등 기기 ↔ 서버 통신

기기(ESP32)와 서버(Supabase)가 주고받는 내용을 한곳에 모은 문서다. 기준: 펌웨어 `fw 0.3.0`, 백엔드 `main` (2026-12-21).

형식이 이 문서와 다르면 아래 **기준 파일**이 맞다. 이 문서는 기준 파일을 읽기 쉽게 모은 것이다.

| 기준 파일 | 내용 |
|---|---|
| [`hardware/share_ai/openapi.yaml`](../../hardware/share_ai/openapi.yaml) | 요청(I1)·응답(I2) 형식. 바꾸려면 하드웨어·백엔드 둘 다 승인 |
| [`hardware/firmware/anbu_light/uplink.h`](../../hardware/firmware/anbu_light/uplink.h) | 기기가 실제로 만드는 JSON, 전송 주기, 대기열 |
| [`software/backend/supabase/functions/ingest/ingest.ts`](../../software/backend/supabase/functions/ingest/ingest.ts) | 서버 수신 함수 (배포 기준) |
| [`software/backend/docs/I2_응답_제안.md`](../../software/backend/docs/I2_응답_제안.md) | 응답 규칙과 정한 답 (2026-12-17) |
| [`software/backend/supabase/migrations/`](../../software/backend/supabase/migrations/) | 알림·연결 끊김·푸시 처리 |

## 1. 통신 방식

**HTTPS 요청 한 가지만 쓴다.** 기기가 약 10초마다 기록 묶음을 `POST /ingest`로 보내고, 서버는 그 응답에 기기가 할 일을 담는다. 서버가 기기에 먼저 연결하는 길은 없다.

```
[기기 ESP32] --HTTPS POST /ingest (JSON 묶음)--> [Supabase Edge Function: ingest]
     ^                                                  |
     |   200 응답 (alerts, commands, voice, settings)   v
     +--------------------------------------------- [DB: records]
                                                        | 트리거·1분 예약 작업
                                                        v
                                            [alerts] --> [push 함수] --> FCM --> 보호자 앱
                                                        |
                                                        +--> 기관 대시보드 (조회)
```

- **MQTT는 쓰지 않는다.** 약속 I1(확정)이 HTTPS다. Supabase에는 MQTT 중계 서버(broker)가 없어서, 쓰려면 별도 서비스와 DB 연결 코드가 더 필요하다. 바꾸려면 I1 변경이라 하드웨어·백엔드 둘 다 승인해야 한다.
- 서버 → 기기 전달(알림 결과, 알림 해제, 음성)은 다음 요청의 응답에 실어 보내므로 최대 약 10초 늦다.
- 시각은 기기가 NTP(`kr.pool.ntp.org`, `time.google.com`)로 맞춘다. 시각을 맞추기 전에는 HTTPS를 보내지 않는다 (인증서 확인에 시각이 필요하다).
- 같은 Wi-Fi의 Mac 수신기(HTTP)로 보내는 시험 경로도 있다. `cloud.h`의 `CLOUD_URL`이 비어 있으면 그쪽으로 간다.

## 2. 문서

| 문서 | 내용 |
|---|---|
| [01_요청.md](01_요청.md) | 기기 → 서버: 헤더, 묶음 JSON, 기록 4종류, 사건 16개, 전송 주기 |
| [02_응답.md](02_응답.md) | 서버 → 기기: 응답 코드, `alerts`·`commands`·`voice`·`settings` |
| [03_서버_처리.md](03_서버_처리.md) | 받은 기록으로 서버가 하는 일: 저장, 알림, 단계 올림, 연결 끊김, 푸시 |
| [04_등록_보안_시험.md](04_등록_보안_시험.md) | 기기 ID·토큰·QR 등록, 보안 규칙, 시험 방법 |

## 3. 지금 상태

| 항목 | 상태 |
|---|---|
| 기기 → 서버 기록 전송 (I1) | **확정·동작.** 실제 기기 `anbu-001`의 기록이 클라우드 `records`에 들어옴 (마지막 2026-12-17 UTC). 2026-12-19 배포 뒤 수신 함수로는 아직 기기 전송을 확인하지 않았다 |
| 서버 응답에 `alerts`·`commands` (I2) | **서버는 보냄** (2026-12-17). 펌웨어는 아직 응답 본문을 읽지 않는다 |
| 알림 생성·단계 올림·연결 끊김 | 서버 동작 (B3·B4·B5, 2026-12-19 배포) |
| 보호자 푸시 (FCM) | 서버 배포됨 (B6). 앱으로 실제 도착 확인은 아직 |
| 가족 음성 내려받기 (`voice`) | 미구현. 지금은 `null` (B8) |
| QR 기기 등록 | 미구현. 등록 함수 `register_device`는 B9 |
| 생활 시간 설정 (`settings`) | 서버 구현 (B14, 2026-12-25). 모든 200 응답에 넣는다. 펌웨어 적용(H14)은 아직 |

## 4. 기기 쪽 할 일 (펌웨어)

정한 내용은 [I2 응답 제안](../../software/backend/docs/I2_응답_제안.md) 8절이다. 자세한 동작은 [02_응답.md](02_응답.md).

| # | 할 일 | PRD |
|---|---|---|
| 1 | 200 응답 본문(JSON)을 읽는다 | H3 |
| 2 | `alerts[].notified`가 `true`일 때만 "알림을 보냈어요", `false`면 다른 안내 | H3 |
| 3 | 마지막 `emergency`·`check_no_response`의 `seq`를 기억하고 `alert_closed` 명령으로 알림 상태를 푼다. 기록 `alert_closed`의 `value`는 1 | H4 |
| 4 | 부팅 뒤 첫 온도 판정을 기록한다 (정상이면 `temp_normal`) | I2 8절 4번 |
| 5 | 대기열이 넘치면 `env`·`motion`부터 버리고 `event`는 지킨다 | I2 8절 7번 |
| 6 | 400·401·413처럼 다시 보내도 안 되는 응답에서 대기열이 영원히 막히지 않게 한다 | 아래 메모 |
| 7 | (B8) 묶음에 `voice_version`을 넣고, 응답의 `voice`로 음성을 내려받는다 | H9 |
| 8 | 펌웨어 버전 문자열 `"0.3.0"`이 `uplink.h`에 고정돼 있다. 바뀔 때 함께 올린다 | |
| 9 | (B14) 응답의 `settings`를 NVS에 저장하고 밤·무동작 판정·부재에 적용한다 ([02_응답.md](02_응답.md) 7절) | H14 |

메모 (6번): 지금 펌웨어는 200이 아니면 같은 묶음을 10초마다 계속 보낸다. 서버 수신 함수는 기록 하나가 잘못돼도 따로 보관하고 200을 주므로 보통은 문제가 없다. 다만 토큰이 틀리면(401) 그 기기의 기록이 하나도 올라가지 않고 대기열만 찬다. 어떻게 할지는 정하지 않았다 (**미정**).
