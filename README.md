# 제로 조작 안부등 (팀 에빼시)

인덕대 2026 지역문제해결 메이커톤 · 노원구 고령 1인가구 안부확인.

어르신은 아무것도 조작하지 않는다. 거실 기기가 움직임과 실내 온도를 살피다가 이상하면 가족 목소리로 먼저 묻고, 버튼 응답이 없으면 보호자 → 기관 순서로 알린다.

**처음이면 [docs/PRD.md](docs/PRD.md)부터 읽고, 아래 표에서 자기 시작 문서로 간다.**

## 역할

| 담당 | 맡은 일 | 시작 문서 | 폴더 |
|---|---|---|---|
| 노정운 (팀장, 정보통신) | ESP32 하드웨어·펌웨어, 케이스, PPT | [hardware/README.md](hardware/README.md) | `hardware/`, `docs/` |
| 김용현 | 디자인, 보호자 앱(Flutter·Android) | [software/frontend/README.md](software/frontend/README.md) | `software/frontend/app/` |
| 조성은 | 디자인, 기관 대시보드(React 웹) | [software/frontend/README.md](software/frontend/README.md) | `software/frontend/dashboard/` |
| 구승민 | AI(이상 판정), 백엔드(Supabase·알림·푸시) | [software/ai/README.md](software/ai/README.md), [software/backend/README.md](software/backend/README.md) | `software/ai/`, `software/backend/` |

지도교수 남현우.

## 지금 상태 (2026-12-01)

| 부분 | 상태 |
|---|---|
| 기기 1대째 | 센서·버튼·LED·음성·판정 동작, Mac 수신 확인 |
| 클라우드 수신 (Supabase 서울) | 샘플 전송 통과, 실제 기기 전송 미확인 |
| 알림·앱·대시보드 | 없음 (이번 달 작업) |

## 폴더

```
docs/        PRD, 피드백, 일정 변경안, 구매 목록, 참고 링크
research/    노원구 통계·정책·예산, 동종 서비스, 비용, 인터뷰 질문지
hardware/    배선, 점검 코드, 펌웨어, 기기 API(share_ai), 클라우드 수신(cloud)
software/    설계 초안, frontend/, backend/, ai/
```

## 주요 날짜

| 날짜 | 할 일 |
|---|---|
| 12.03 | PRD 결정 회의, 2차 학습보고서 |
| 12.10 | 서버–기기(I2)·서버–앱(I3) 약속 확정 |
| 12.17 | 통합 테스트: 비상 버튼 → 보호자 푸시 |
| 12.23 | AI 구독 시작 |
| 12.30 | 중간발표, 시범 운영 시작 |
| 1.15 | 지원금 사용 마감 |
| 1.18 | 최종 발표자료·A0 패널, 리허설 |
| 1.21~22 | 경진대회 |

## 작업 규칙

- `main`에 바로 올리지 않는다. 가지 이름, 커밋 메시지, PR, 검증 방법, AI 사용 기록은 [CONTRIBUTING.md](CONTRIBUTING.md)를 따른다 (V 모델, GitHub Flow, Conventional Commits). 예외로 보호자 앱(`software/frontend/app/`)만 바꾸는 커밋은 담당(김용현)이 `flutter analyze`를 통과시킨 뒤 `main`에 바로 올릴 수 있다. `.claude/hooks/guard.py`가 아직 막으므로 훅을 고친 뒤에 적용된다.
- 기기–서버, 서버–앱 약속(PRD 8장)을 바꾸면 양쪽 담당이 같이 승인한다.
- **올리지 않는 것:** Wi-Fi 비밀번호, 기기 토큰, Supabase secret·`service_role` 키, `.env`, `secrets.h`, 실제 수집 기록(`hardware/collector/data/`, AI 분석용으로 내보낸 `software/ai/data/`와 그 결과 `software/ai/out/`), 가족 음성 원본, 서명된 제출 문서. `.gitignore`에 들어 있다. 실수로 올렸으면 바로 팀장에게 알린다 (키는 새로 발급해야 한다).
- 실제 어르신 이름·주소·연락처는 쓰지 않는다. 별칭만.
