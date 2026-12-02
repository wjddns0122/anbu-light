# AI·백엔드 (구승민)

Supabase(서울, 무료 요금제) 위에 DB·알림 단계·푸시·이상 판정을 만든다. 기기에서 데이터를 받는 부분은 이미 동작한다.

## 먼저 읽기 (40분)

1. [PRD](../../docs/PRD.md) 5장 시나리오, 6.2 기능, 8장 약속(I1~I3)과 공통 용어, 9장 결정
2. [share_ai/README.md](../../hardware/share_ai/README.md): 기기가 실제로 보내는 것, 서버 규칙, 학습 데이터 한계
3. [설계 초안](../설계.md) 3장 알림 단계, 4장 기관 연계, 7장 표, 9장 비용
4. [hardware/cloud/](../../hardware/cloud/README.md): 지금 수신 함수와 표

## 이미 있는 것

| 무엇 | 위치 | 상태 |
|---|---|---|
| 수신 함수 `POST /ingest` | [hardware/cloud/ingest/index.ts](../../hardware/cloud/ingest/index.ts) | 샘플 4항목 통과. 실제 기기 전송은 미확인 |
| 표 `devices`, `records`, `rejected_records` | [hardware/cloud/schema.sql](../../hardware/cloud/schema.sql) | RLS 켬, 정책 없음 (공개 키로 접근 불가) |
| API 규격 | [openapi.yaml](../../hardware/share_ai/openapi.yaml) | 확정 (I1) |
| 기기 없이 시험 | [send_sample.py](../../hardware/share_ai/send_sample.py) | 4항목이 모두 `OK`면 통과 |
| 전처리 예시 (pandas) | share_ai/README.md 6장 | 지금 데이터는 전부 시험 모드라 필터 후 0건 |

Supabase 프로젝트 `anbu-light` 접근은 팀장에게 요청한다. 조직 초대는 같은 조직의 다른 프로젝트도 보일 수 있으니 권한 범위를 먼저 확인한다. **기기 토큰과 secret 키(옛 `service_role`)는 채팅·저장소에 올리지 않는다.** 옛 `anon`·`service_role` 키는 2027년 초 폐지 예정이라 새 publishable·secret 키로 옮긴다. 지금 `ingest`는 `SUPABASE_SERVICE_ROLE_KEY` 환경 변수를 쓰므로 바꿀 때 같이 확인한다.

푸시: 보호자 앱은 Flutter(Android)이고 **Firebase Cloud Messaging**으로 보낸다 (PRD D3-1). Supabase 문서에 FCM 푸시 예제가 있다. "알림 표 insert → DB webhook → 푸시 함수" 구조로 만들고, Firebase 서비스 계정 키는 Supabase secret에만 둔다 (저장소·채팅 금지). 대시보드는 푸시 없이 1분마다 새로 고친다.

## 이번 주 할 일

| 순서 | 할 일 | 끝 | ID |
|---|---|---|---|
| 1 | Supabase 접근 받고 `send_sample.py`로 수신 확인 | 12.03 | B0 |
| 2 | 표 설계: `households`, `members`(역할), `household_members`, `alerts`, `alert_actions`(종료 사유 포함), `voice_messages`, `push_tokens`(FCM), `devices`에 가구 연결 | 12.07 | B1 |
| 3 | RLS 정책: 보호자는 자기 가구, 담당자는 배정 가구 | 12.10 | B2 |
| 4 | **I2 확정** (하드웨어와): 응답에 알림 결과, 종료 명령 | 12.10 | B3 |
| 5 | **I3 확정** (프론트와): 조회할 뷰, 상태 변경 함수(`ack_alert`, `close_alert(reason)` 등) | 12.10 | B7 |
| 6 | 알림 단계·끊김 검사 예약 작업 (1분) | 12.14 | B4, B5 |
| 7 | Firebase 프로젝트, FCM 푸시 발송 함수 | 12.17 통합 테스트 | B6 |
| 8 | QR 기기 등록(B9), 가족 음성 저장·내려받기 주소(B8) | 12.23 | B8, B9 |

프론트는 12.10까지 [frontend/mock/data.json](../frontend/mock/data.json)으로 만든다. 뷰의 필드 이름을 이 파일과 맞추면 프론트가 바로 붙일 수 있다. 다르게 정하면 이 파일도 같이 고친다.

## 코드 위치

- 새 코드: `software/backend/supabase/` (`migrations/`, `functions/`). 12.01 논의에 따라 오픈소스 Supabase를 로컬에서 먼저 돌린다. 실행 방법과 기능 목록은 [docs/README.md](docs/README.md).
- 지금 수신 함수는 `hardware/cloud/`에 있다. 옮길 때는 하드웨어 담당에게 알린다. 함수 이름·주소(`/functions/v1/ingest`)를 바꾸면 펌웨어를 다시 올려야 하고, 도메인을 바꾸면 펌웨어의 서버 인증서도 바꿔야 한다.

## 서버 규칙 (기기 쪽에서 정한 것, 어기면 기기 전송이 막힌다)

1. 성공은 **정확히 200**. 201·204는 기기가 실패로 본다.
2. 중복 제거 열쇠 `(device_id, boot_id, seq)`. 이미 있는 기록도 200.
3. 잘못된 기록이 섞여도 묶음 전체를 400으로 거절하지 않는다. `rejected_records`에 넣고 200.
4. 모르는 `type`·`name`·필드도 저장한다.

## 알림 만들기 기준

| 기록 | 알림 | 1차 | 2차 |
|---|---|---|---|
| `event` `emergency` | `emergency` | 보호자 + 기관 **동시** | - |
| `event` `check_no_response` | `no_response` | 보호자 | 30분 미확인 → 기관 |
| `event` `temp_high` / `temp_low` | `temp_high` / `temp_low` | 보호자 | 기상청 특보 중이면 기관 |
| `event` `temp_normal` | 온도 알림을 "해소"로 표시 | | |
| 수신 없음 (D5) | 10분 → 상태 `offline` 표시 | 1시간 → 보호자 알림 | 6시간 → 기관 |

- 늦게 도착한 비상도 알린다. 발생 시각(`t_ms`)과 받은 시각을 같이 저장한다.
- `test_mode: true` 기기의 알림은 시험 표시를 붙여 구분한다.
- 야간(22~07시) 무동작은 기기가 판정하지 않는다. 비상은 항상.

## AI (이상 판정)

| 순서 | 할 일 | 끝 | ID |
|---|---|---|---|
| 1 | `records` → 시간대별 움직임 횟수·온습도 최저/평균/최고 뷰 (대시보드 그래프에도 쓴다) | 12.17 | A1 |
| 2 | 개인 기준값: 처음 14일은 8시간, 이후 최근 14일 낮 최장 무동작 + 여유, 4~12시간으로 제한. 시간대별·평일/주말별 기준(Wilhelm & Wahl 2024, 참고자료)도 비교. 시범 운영 14일 데이터가 필요 | 1.14 | A2 |
| 3 | 시범 운영 오탐·미탐 분석 → 판정값 조정 | 1.11 | A4 |

- **라벨이 없다.** 알림 종료 사유(정상, 외출, 병원, 119 이송, 기기 문제, 오작동)를 라벨로 쓴다. 그래서 B1 표에 종료 사유가 꼭 있어야 한다.
- 데이터가 비면 "움직임 없음"이 아니라 끊김일 수 있다. 온습도 기록(1분마다)으로 기기가 살아 있었는지 먼저 본다.
- 계산한 기준값을 기기에 내려보내려면 I2 응답에 넣는다 (하드웨어와 합의, P2).
- 보고서·발표에는 데이터가 쌓이기 전 모델 성능을 쓰지 않는다.

## 비용

지금 펌웨어는 기기 1대가 하루 약 1,440회 이상 요청한다. 무료 함수 호출 한도 안에서 기기 10대 안팎이다. 시제품 2대는 문제없고, 확장 비용표(설계 초안 9장)는 이 수치로 다시 계산한다.

## 참고

[docs/참고자료.md](../../docs/참고자료.md)의 "AI·백엔드" 절.
