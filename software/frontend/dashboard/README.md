# 기관 대시보드 (React 웹)

안부등 기관 대시보드. 요구사항은 [PRD](../../../docs/PRD.md) 6.3, 화면 목록은 [프런트 README](../README.md).

Figma 확정 디자인("R2 shadcn 차트", 기관 대시보드 D1~D8)의 화면을 서버–앱 약속 I3([I3 조회 제안](../../backend/docs/I3_조회_제안.md))에 맞춰 Supabase에 연결했다.

- 서버 주소와 키를 넣으면 실제 서버에서 읽고 쓴다 (이메일 6자리 코드 로그인, 담당자만 들어온다).
- 넣지 않으면 **지어낸 예시 자료**로 화면을 보여 준다. 이때 화면 위에 안내 줄이 뜨고, 바꾼 내용은 저장되지 않는다.

Vite + React + TypeScript. Node 22.12 이상이 필요하다 (CI는 Node 24로 돈다).

## 실행

명령은 이 폴더(`software/frontend/dashboard/`)에서 실행한다.

```bash
npm install      # 처음 한 번
npm run dev      # 개발 서버 (http://localhost:5173)
npm run build    # 타입 검사 + 빌드 (dist/)
npm run lint     # oxlint
npm test         # 시험 (vitest, jsdom). Node 22.22 이상
```

## 서버에 연결하기

1. `.env.example`을 `.env.local`로 복사한다.
2. `VITE_SUPABASE_URL`(프로젝트 주소)과 `VITE_SUPABASE_PUBLISHABLE_KEY`(publishable 키)를 넣는다. 값은 백엔드 담당(구승민)에게 직접 받는다.
3. `npm run dev`를 다시 시작한다. 화면 위의 "서버에 연결하지 않았어요" 줄이 사라지면 서버에 붙은 것이다.

- **publishable 키만** 넣는다. secret 키와 `service_role` 키는 브라우저에 그대로 나가므로 넣지 않는다 (넣으면 시작할 때 오류를 낸다).
- `.env.local`은 커밋하지 않는다 (저장소 `.gitignore`에 있다).
- 로그인하려면 운영자가 Supabase에서 담당자 계정을 만들고(역할 `staff`) 가구를 배정해 두어야 한다 (I3 6절). 담당자가 아닌 계정은 코드가 맞아도 들어오지 못한다.
- 로컬 Supabase(`software/backend/docs/README.md`)에 붙일 때는 주소가 `http://127.0.0.1:54321`이고, 로그인 코드는 로컬 메일함(Mailpit)에서 본다.

## 화면

| 주소 | 화면 | Figma | PRD |
|---|---|---|---|
| `/login` | 로그인 (이메일 → 6자리 코드, 담당자 확인) | D1 | F2 |
| `/` | 가구 목록. 아무도 확인하지 않은 비상 알림이 있으면 어느 화면에서든 비상 창이 뜬다 | D2, D8 | F6 |
| `/households/:id` | 가구 상세, 방문 결과 입력, 생활 시간 보기·바꾸기 | D3, D4 | F6, F15 |
| `/alerts` | 알림 이력 | D5 | F6 |
| `/stats` | 통계 | D6 | F11 |
| `/devices` | 기기 관리 | D7 | |
| `/briefing` | 브리핑(오늘·주간)과 채팅 | 없음 | 번호 없음 ([AI 브리핑·채팅](../../backend/docs/AI_브리핑_채팅.md) 7절) |

디자인 기준 크기는 1440×900이다. 폭 1200px 미만은 아직 다듬지 않았다 (브리핑·채팅만 1024px까지 본다).

### 브리핑·채팅

서버 함수 `briefing`, `chat`을 부른다. 요청과 응답의 모양, 화면에서 지킬 것 여덟 가지는 [AI 브리핑·채팅](../../backend/docs/AI_브리핑_채팅.md) 7절이 기준이다.

- **AI가 꺼져 있어도 정상이다.** 요약 칸이 빠지고 서버가 쓴 사실 문장만 보인다. 오류가 아니다.
- 브리핑은 화면을 열 때와 "새로 고침"을 누를 때만 부른다. 다른 화면처럼 1분마다 다시 읽지 않는다.
- 채팅은 질문 하나만 보낸다. 주고받은 것은 저장하지 않고, 화면을 떠나면 사라진다.
- 예시 자료에서는 오늘 브리핑이 AI 요약과 `notice`가 있는 모양, 주간 브리핑이 AI가 꺼진 모양이다.
- Figma에 없는 화면이라 다른 화면의 카드와 토큰을 따라 만들었다.

## 폴더

```
index.html              제목, 언어(ko)
src/
├── main.tsx            시작점
├── App.tsx             화면 주소 (화면마다 따로 불러온다)
├── index.css           색·글자 토큰 (Figma 변수 이름 그대로), 기본 모양
├── layouts/            사이드바 틀(AppShell), 머리 줄(PageHeader), 로그인 확인(RequireStaff)
├── pages/              화면 하나에 파일 한 쌍 (tsx + css)
├── components/         여러 화면이 같이 쓰는 부품 (카드, 상태 배지, 표 모양, 대화상자 …)
│   └── charts/         차트 부품 (Recharts 또는 div 막대)
├── data/               서버 자료와 표시 규칙 (아래 "자료")
│   └── mock/           서버 없이 볼 때 쓰는 지어낸 자료
└── assets/icons/       Figma에서 내려받은 아이콘 SVG
```

## 자료 (`src/data/`)

화면은 서버를 직접 부르지 않고 아래 창구만 쓴다. 그래서 서버와 예시 자료를 같은 화면으로 본다.

| 파일 | 하는 일 |
|---|---|
| `db.ts` | 서버가 주는 행의 모양 (I3의 표·뷰 열 이름 그대로). 기준은 `software/backend/supabase/migrations/` |
| `api.ts` | 읽기·쓰기 창구(`data`)와 로그인 창구(`auth`). 주소·키가 있으면 `supabase-api.ts`, 없으면 `mock/api.ts` |
| `supabase.ts`, `supabase-api.ts` | Supabase 연결과 조회. 읽기는 표·뷰, 쓰기는 서버 함수(RPC)만 쓴다 |
| `mock/store.ts`, `mock/api.ts`, `mock/ai.ts` | 지어낸 자료와, 서버 함수가 하는 일을 흉내 낸 구현. 시각은 페이지를 연 때를 기준으로 만든다 |
| `queries.ts` | 화면이 쓰는 조회·처리 훅 (TanStack Query). 1분마다 다시 읽는다 (실시간 구독은 쓰지 않는다. 브리핑은 저절로 읽지 않는다) |
| `AuthProvider.tsx`, `auth-context.ts` | 로그인 상태와 담당자 확인 |
| `alert-view.ts`, `household-view.ts`, `activity.ts` | 표시 규칙: 알림 통계 정의(I3 5절·10절 9번), 가구 상태 표시(I3 3절), 시간 칸 규칙(A1 설계 5.3절) |
| `household-detail-view.ts`, `stats-view.ts`, `device-view.ts`, `device-rules.ts` | 화면별 계산: 가구 상세(방문 시각 확인, 결과 입력 대기), 통계(기간, 값 계산), 기기 관리(연결 띠, 끊김 단계) |
| `life-settings.ts` | 생활 시간(F15, PRD D23): 기본값, 서버 함수와 같은 값 검사(10분 단위, 밤 3~14시간, 확인 시작 4·6·8·12시간, 부재 30일 안), 외출·부재 빠른 선택, 표시 글 |
| `ai.ts` | 브리핑·채팅: 주고받는 모양, 물어볼 수 있는 질문, 오류 글 |
| `format.ts`, `status.ts`, `alert-labels.ts`, `thresholds.ts`, `errors.ts` | 시각·숫자 표시(한국 시간), 이름표, 기준값, 오류 글 |

서버가 주는 값만 보인다. I3가 주지 않는 것(Wi-Fi 신호 세기, 최신 펌웨어 여부, 판정값 반영 여부)은 화면에서 뺐다.

## 만들 때 지킬 것

- **색·글자**: `index.css`의 토큰(`var(--muted-foreground)` 등)만 쓴다. 글꼴은 Pretendard, 줄 높이는 `normal`.
- **테두리**: 이 Figma 파일은 테두리가 크기에 더해진다. 디자인의 여백 값을 그대로 쓰고 CSS `border`를 준다 (여백에서 1px을 빼지 않는다).
- **아이콘**: `src/assets/icons/`에 SVG를 넣고 `components/icons.ts`에 등록한 뒤 `<Icon name="…" size={16} />`로 쓴다. 파일은 고치지 않는다. 글자색을 따라간다.
- **상태 표시**: 색만으로 구분하지 않는다. 글자와 아이콘을 같이 쓴다 (`StatusBadge`).
- **모든 화면 맨 위에** `EmergencyNotice`("위급하면 119", F7)를 둔다. 야간·휴일 안내(PRD D6)는 사이드바에 있다.
- **로고**는 "집 + 빛"(PRD D20)이다. `BrandMark`(청록 바탕 + Figma 「로고 시안」에서 내려받은 `assets/logo/` 심볼)를 쓰고, 파비콘(`public/favicon.svg`)도 같은 모양이다.
- **시험**은 `src/` 안에 `*.test.ts(x)`로 둔다 (vitest + Testing Library, jsdom).
- **차트**는 그림 파일이 아니라 데이터로 그린다.

## 예시 자료

- 서버 주소·키가 없을 때만 쓴다. 가구 8곳과 최근 40일의 알림을 지어냈고, I3가 요청한 경우(시험 알림, 확인 중 끊김, 다시 연결됐지만 열린 끊김 알림, 센서 점검, 기기 없는 가구)를 담았다.
- 어르신은 별칭으로만, 보호자는 "보호자1" 같은 이름과 `010-0000-000x` 꼴의 지어낸 번호로만 쓴다. 실제 이름·주소·연락처를 예시 자료에도 넣지 않는다.
- 프런트 공용 [`../mock/data.json`](../mock/data.json)은 더는 읽지 않는다 (앱이 쓰고 있어 그대로 두었다).

## 아직 없는 것

- **실제 서버에서의 확인.** 이 화면들은 예시 자료로만 확인했다. 서버 주소·키와 담당자 계정이 준비되면 로그인부터 다시 확인한다.
- 방문 요청(`request_visit`)과 방문 결과(`submit_visit_result`, `visit_results`)는 서버에 B7(12.23 예정)로 들어온다. 그 전의 서버에서는 누르면 "서버에 아직 이 기능이 없어요"가 뜬다.
- I3 10절에서 대시보드 합의를 기다리는 항목: 18번(닫힌 알림의 방문 결과 입력. 지금은 백엔드 제안대로 가구 상세에 "결과 입력 대기"와 최근 결과를 보인다), 22번(`alert_no` 번호 방식).
- 기기 관리의 연결 띠는 배정됐지만 첫 수신 전이던 시간을 "연결"로 그린다 (I3에 첫 수신 시각이 없다).
- 비상 창의 알림음과 브라우저 알림(지금은 화면 안 표시만).
- 로그인의 코드 입력 단계는 Figma에 없어 같은 양식 모양으로 만들었다.
- 생활 시간(F15)은 서버 B14(`household_settings`, 기본값 뷰 `household_settings_effective`, `update_household_settings`)가 들어와야 실제로 읽고 쓴다. 그 전의 서버에서는 카드가 기본값(22:00~07:00, 8시간, 부재 없음)을 읽기만 하고 "아직 준비 중"을 보이며 "바꾸기"를 막는다. 기본값 뷰가 없고 표만 있으면 표를 읽는다 (행이 없으면 기본값).
- 생활 시간 대화상자와 로그인의 새 로고 크기(48)는 Figma에 대시보드용 화면이 없어, 보호자 앱 C6과 D4 대화상자 모양, 「로고 시안」의 "작은 크기 48"을 따라 만들었다.
- 시험은 표시 규칙·서버 연결 일부와 생활 시간 카드·대화상자, 브리핑·채팅 화면만 있다. 다른 화면의 자동 시험은 아직 없다.

## 올리지 않는 것

`.env`, `.env.local`은 커밋하지 않는다 (저장소 `.gitignore`에 있음). 올리는 것은 값이 빈 `.env.example`뿐이다. Supabase는 publishable 키만 쓰고 secret 키는 넣지 않는다.
