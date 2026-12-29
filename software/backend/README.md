# 백엔드 (구승민)

Supabase(서울, 무료 요금제) 위에 DB·알림 단계·푸시를 만든다. 기기에서 데이터를 받는 부분은 이미 동작한다. AI(이상 판정)는 [software/ai/](../ai/README.md)에서 한다.

## 먼저 읽기 (40분)

1. [PRD](../../docs/PRD.md) 5장 시나리오, 6.2 기능, 8장 약속(I1~I3)과 공통 용어, 9장 결정
2. [share_ai/README.md](../../hardware/share_ai/README.md): 기기가 실제로 보내는 것, 서버 규칙, 학습 데이터 한계
3. [설계 초안](../설계.md) 3장 알림 단계, 4장 기관 연계, 7장 표, 9장 비용
4. [hardware/cloud/](../../hardware/cloud/README.md): 처음 만든 수신 함수와 표 (옛 사본)

## 이미 있는 것

| 무엇 | 위치 | 상태 |
|---|---|---|
| 수신 함수 `POST /ingest` | [supabase/functions/ingest/](supabase/functions/ingest/) | 샘플 4항목 통과. 실제 기기(1호기, 실제 모드)의 클라우드 전송 확인 (12.27, PR #91) |
| 표 `devices`, `records`, `rejected_records` | [supabase/migrations/](supabase/migrations/)의 첫 파일 | RLS 켬. `records`·`rejected_records`는 정책이 없어 앱이 읽지 못하고, `devices`는 자기 가구의 열 세 개만 읽는다 (B2) |
| API 규격 | [openapi.yaml](../../hardware/share_ai/openapi.yaml) | 확정 (I1) |
| 기기 없이 시험 | [send_sample.py](../../hardware/share_ai/send_sample.py) | 4항목이 모두 `OK`면 통과 |

Supabase 프로젝트 `anbu-light` 접근은 팀장에게 요청한다. 조직 초대는 같은 조직의 다른 프로젝트도 보일 수 있으니 권한 범위를 먼저 확인한다. **기기 토큰과 secret 키(옛 `service_role`)는 채팅·저장소에 올리지 않는다.** 옛 `anon`·`service_role` 키는 2027년 초 폐지 예정이라 새 publishable·secret 키로 옮긴다. 지금 함수 네 개(`ingest`·`push`·`weather`·`voice-push`)는 `SUPABASE_SERVICE_ROLE_KEY` 환경 변수를 쓰므로 바꿀 때 같이 확인한다.

푸시: Firebase는 푸시(FCM) 전용으로 쓴다 (PRD D11, 2026-12-16 다시 정함). 보호자 앱에는 Edge Function `push`가 FCM HTTP v1로 보낸다. 설계와 설정은 [docs/B6_푸시.md](docs/B6_푸시.md). 대시보드는 푸시 없이 1분마다 새로 고친다.

## 이번 주 할 일

아래 12월 일정의 코드는 모두 병합했다. 남은 일은 [docs/README.md](docs/README.md)의 빈칸을 본다.

| 순서 | 할 일 | 끝 | ID |
|---|---|---|---|
| 1 | Supabase 접근 받고 `send_sample.py`로 수신 확인 | 12.03 | B0 |
| 2 | 표 설계: `households`, `members`(역할), `household_members`, `alerts`(종료 사유 `close_reason` 포함), `alert_actions`, `voice_messages`, `push_tokens`(B6), `devices`에 가구 연결 | 12.07 | B1 |
| 3 | RLS 정책: 보호자는 자기 가구, 담당자는 배정 가구 | 12.10 | B2 |
| 4 | **I2 확정** (하드웨어와): 응답에 알림 결과, 종료 명령 | 12.10 | B3 |
| 5 | **I3 확정** (프론트와): 조회할 뷰, 상태 변경 함수(`ack_alert`, `close_alert(reason)` 등) | 12.10 | B7 |
| 6 | 알림 단계·끊김 검사 예약 작업 (1분) | 12.14 | B4, B5 |
| 7 | FCM 푸시 발송 함수 (PRD D11) | 12.17 통합 테스트 | B6 |
| 8 | QR 기기 등록(B9), 가족 음성 저장·내려받기 주소(B8) | 12.23 | B8, B9 |

앱과 대시보드는 [I3](docs/I3_조회_제안.md)의 표·뷰·함수로 서버에 연결했다 (PR #49·#50·#56).

## 코드 위치

- 새 코드: `software/backend/supabase/` (`migrations/`, `functions/`). 12.01 논의에 따라 오픈소스 Supabase를 로컬에서 먼저 돌린다. 실행 방법과 기능 목록은 [docs/README.md](docs/README.md).
- AI 분석 코드(파이썬)는 `software/ai/`에 둔다. 앱·대시보드에 보이는 AI 결과(A1 집계, A3 상담 권장)는 이 폴더의 `supabase/`에 둔다.
- 수신 함수는 `supabase/functions/ingest/`에 있고 CI가 여기서 배포한다. `hardware/cloud/`의 것은 옛 사본이다. 함수 이름·주소(`/functions/v1/ingest`)를 바꾸면 펌웨어를 다시 올려야 하고, 도메인을 바꾸면 펌웨어의 서버 인증서도 바꿔야 한다.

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
| `event` `temp_normal` | 아무도 처리하지 않은 온도 알림을 종료(사유 `normal`) | | |
| 수신 없음 (D5) | 10분 → 상태 `offline` 표시 | 1시간 → 보호자 알림 | 6시간 → 기관 |

외출·부재 중인 가구(B14 생활 시간 설정)는 수신 없음의 1·2차 알림을 보내지 않는다. 상태 표시는 그대로다.

- 늦게 도착한 비상도 알린다. 발생 시각(`t_ms`)과 받은 시각을 같이 저장한다.
- `test_mode: true` 기기의 알림은 시험 표시를 붙여 구분한다.
- 야간(가구마다 정한 주무시는 시간, 기본 22~07시) 무동작은 기기가 판정하지 않는다. 비상은 항상.

## AI (이상 판정)

A1~A4의 할 일, 데이터 규칙, 개발 환경은 [software/ai/README.md](../ai/README.md)에 있다. 앱·대시보드에 보이는 AI 결과는 [docs/README.md](docs/README.md) B2 절의 권한 규칙과 권한 시험을 따른다.

## 비용

지금 펌웨어는 기기 1대가 하루 약 4,900회 이상 함수를 부른다. 수신이 약 1,440회 이상, 음성 바로 보내기의 대기 연결이 약 3,500회다 ([B13](docs/B13_음성_바로_보내기.md) 6절). 한 달이면 1대에 약 15만 회라, 무료 함수 호출 한도(월 50만 회) 안에서는 시범 운영 2대가 맞다 (PRD 7장). 확장 비용표(설계 초안 9장)는 이 수치로 다시 계산한다.

## 참고

[docs/참고자료.md](../../docs/참고자료.md)의 "AI·백엔드" 절.
