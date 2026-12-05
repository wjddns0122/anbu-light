# 제로 조작 안부등 (팀 에빼시)

인덕대 2026 지역문제해결 메이커톤. 노원구 고령 1인가구 안부확인.
구성: ESP32 장치(PIR, SHT31, 큰 버튼, LED 링, 스피커) + 보호자 앱(Flutter, Android) + 기관 대시보드(React 웹) + 서버(Supabase, HTTPS, 푸시).
결정 사항은 `docs/PRD.md` 9장이 기준이다. 바꾸려면 팀장(노정운)에게 먼저 묻는다.
팀: 노정운(팀장), 조성은, 김용현, 구승민. 지도교수 남현우.

## 역할과 폴더
- 노정운: 하드웨어·펌웨어·케이스·PPT → `hardware/`, `docs/`
- 김용현: 디자인·보호자 앱(Flutter) → `software/frontend/app/`
- 조성은: 디자인·기관 대시보드(React 웹) → `software/frontend/dashboard/`
- 구승민: AI·백엔드 → `software/ai/`, `software/backend/`
- 조사 → `research/`
다른 담당 폴더를 고치기 전에 사용자에게 확인한다.

## 먼저 읽기
- `docs/PRD.md` (요구사항, 약속 I1~I3, 공통 용어, 일정)
- `CONTRIBUTING.md` (V 모델, 가지·커밋·PR 형식, 검증 방법. 세션마다 형식을 새로 만들지 않는다)
- 자기 역할 README (`hardware/README.md`, `software/frontend/README.md`, `software/backend/README.md`, `software/ai/README.md`)
- `docs/피드백_2026-11-20.md`

## 약속
- 기기 → 서버 API: `hardware/share_ai/openapi.yaml` (확정). 바꾸면 하드웨어·백엔드 둘 다 승인.
- 배선: `hardware/배선.md`가 기준 (실물 확인 완료). ESP32 GPIO: PIR 27 / SHT31 SDA 21, SCL 22 / 버튼 32 / LED 링 18 / 앰프 BCLK 26, LRC 25, DIN 33.

## 금지
- `secrets.h`, 기기 토큰, Wi-Fi 비밀번호, Supabase secret·`service_role` 키, `.env`, 실제 수집 기록, 가족 음성 원본을 커밋·출력하지 않는다.
- 실제 어르신 이름·주소·연락처를 쓰지 않는다. 별칭만.
- `main`에 직접 커밋하지 않는다. 가지(`hw/`, `fe/`, `be/`, `ai/`, `docs/`) + PR.
  - 예외: 보호자 앱(`software/frontend/app/`)은 김용현 혼자 개발하므로, 그 폴더만 바꾸는 커밋은 `main`에 바로 커밋·푸시해도 된다. 푸시 전에 `flutter analyze`를 통과시킨다. `.claude/hooks/guard.py`가 아직 main 커밋을 막으므로 훅을 고친 뒤에 적용된다.

## 제약
- 지원금 50만 원(AI 구독 33.5만, 활동비 16.5만, 남은 돈 550원). 사용 마감 2027.1.15, 정산 1.18.
- 품목 변경은 운영본부 사전 협의 필요.
