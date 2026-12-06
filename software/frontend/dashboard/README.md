# 기관 대시보드 (React 웹)

안부등 기관 대시보드. 요구사항은 [PRD](../../../docs/PRD.md) 6.3, 화면 목록은 [프런트 README](../README.md).

Figma 확정 디자인("R2 shadcn 차트", 기관 대시보드 D1~D8)의 화면을 **가짜 데이터로** 구현했다. 서버 연결은 아직 없다 (로그인도 실제 인증이 아니다).

Vite + React + TypeScript. Node 20.19 이상 또는 22.12 이상이 필요하다.

## 실행

명령은 이 폴더(`software/frontend/dashboard/`)에서 실행한다.

```bash
npm install      # 처음 한 번
npm run dev      # 개발 서버 (http://localhost:5173)
npm run build    # 타입 검사 + 빌드 (dist/)
npm run lint     # oxlint
```

## 화면

| 주소 | 화면 | Figma | PRD |
|---|---|---|---|
| `/login` | 로그인 (이메일 → 6자리 코드) | D1 | F2 |
| `/` | 가구 목록. 처리 안 된 비상 알림이 있으면 비상 창이 뜬다 | D2, D8 | F6 |
| `/households/:id` | 가구 상세, 방문 결과 입력 | D3, D4 | F6 |
| `/alerts` | 알림 이력 | D5 | F6 |
| `/stats` | 통계 | D6 | F11 |
| `/devices` | 기기 관리 | D7 | |

디자인 기준 크기는 1440×900이다. 폭 1200px 미만은 아직 다듬지 않았다.

## 폴더

```
index.html              제목, 언어(ko)
src/
├── main.tsx            시작점
├── App.tsx             화면 주소 (화면마다 따로 불러온다)
├── index.css           색·글자 토큰 (Figma 변수 이름 그대로), 기본 모양
├── layouts/            사이드바 틀(AppShell), 머리 줄(PageHeader)
├── pages/              화면 하나에 파일 한 쌍 (tsx + css)
├── components/         여러 화면이 같이 쓰는 부품 (카드, 상태 배지, 표 모양, 대화상자 …)
│   └── charts/         차트 부품 (Recharts 또는 div 막대)
├── data/               데이터 모양(types), 표시 규칙, 가짜 데이터(mock*.ts)
└── assets/icons/       Figma에서 내려받은 아이콘 SVG
```

## 만들 때 지킬 것

- **색·글자**: `index.css`의 토큰(`var(--muted-foreground)` 등)만 쓴다. 글꼴은 Pretendard, 줄 높이는 `normal`.
- **테두리**: 이 Figma 파일은 테두리가 크기에 더해진다. 디자인의 여백 값을 그대로 쓰고 CSS `border`를 준다 (여백에서 1px을 빼지 않는다).
- **아이콘**: `src/assets/icons/`에 SVG를 넣고 `components/icons.ts`에 등록한 뒤 `<Icon name="…" size={16} />`로 쓴다. 파일은 고치지 않는다. 글자색을 따라간다.
- **상태 표시**: 색만으로 구분하지 않는다. 글자와 아이콘을 같이 쓴다 (`StatusBadge`).
- **모든 화면 맨 위에** `EmergencyNotice`("위급하면 119", F7)를 둔다. 야간·휴일 안내(PRD D6)는 사이드바에 있다.
- **차트**는 그림 파일이 아니라 데이터로 그린다.

## 가짜 데이터

- 가구·알림은 프런트 공용 [`../mock/data.json`](../mock/data.json)을 `src/data/mock.ts`가 읽는다. 기준 시각은 2026-12-30 10:05에 멈춰 있다.
- 서버에 아직 없는 집계(추이, 통계, 기기 연결 기록 등)는 `src/data/mock-*.ts`에 "예시"로 두었다.
- 서버–앱 약속(I3)이 정해지면 `src/data/`만 Supabase 조회로 바꾼다. 화면은 `types.ts`의 모양에 맞춰 두었다.
- 어르신은 별칭으로만 쓴다. 실제 이름·주소·연락처를 예시 데이터에도 넣지 않는다.

## 아직 없는 것

- 서버 연결(Supabase), 실제 로그인, 1분마다 새로 고침, 실시간 비상 알림.
- 비상 창의 알림음과 브라우저 알림(지금은 화면 안 표시만).
- 로그인의 코드 입력 단계는 Figma에 없어 같은 양식 모양으로 임시로 만들었다.

## 올리지 않는 것

`.env`, `.env.local`은 커밋하지 않는다 (저장소 `.gitignore`에 있음). Supabase는 publishable 키만 쓰고 secret 키는 넣지 않는다.
