# AI 브리핑·채팅

상태: PRD 번호 없음 (2026-12-28 구승민 결정으로 진행). 1단계(문장, Gemini, 검사)와 2단계(DB 조회, `briefing`·`chat` 함수), 5단계(`mcp` 함수)를 만들었다. 대시보드 화면은 "브리핑·채팅"(`/briefing`, PR #112)이다.

- 화면을 고칠 때는 [7절 대시보드에서 부르기](#7-대시보드에서-부르기)만 보면 된다.
- 켜고 끄는 법과 문제가 생겼을 때 볼 곳은 [8절](#8-켜기-끄기-문제-찾기)이다.
- 같은 조회 도구를 MCP로 여는 함수와 시연 순서는 [9절](#9-mcp로-여는-조회-도구)이다.
- 화면 약속(I3)에 넣는 것은 프론트 합의 뒤에 한다. 그 전까지 요청과 응답의 기준은 이 문서다.

기관 담당자가 대시보드를 열면 먼저 볼 집과 까닭을 요약해 보이고, 정해진 질문 다섯 가지에 답한다. 집과 알림을 센 말, 순서, 답은 서버가 쓴다. AI(Gemini)는 할 일이 남은 집의 상황을 잇고 줄이는 것과 모호한 질문 고르기만 한다. 비상 알림은 이 코드와 상관없다.

## 1. 동작

```
브리핑: 조회 결과 → 이름 가리기 → 사실 문장(번호)
        ├ 센 문장 (모든 가구) ─────────────────────────────→ 요약의 첫머리
        └ 할 일이 남고 설정에 적힌 집의 문장 → Gemini → 검사 → 별칭 되돌리기 → 그 뒤
채팅:   질문 → 길이 자르기 → 위급(가리기 전의 글) → 번호·이름 가리기 → 의료 → 범위 밖 → 다섯 질문 (규칙) → 못 고르면 Gemini가 목록에서 하나 → 서버 문장으로 답
```

| 파일 (`supabase/functions/_shared/briefing/`) | 하는 일 |
|---|---|
| `types.ts` | 입력. I3 조회와 열 이름이 같다. 전화번호, 메모, 보호자 이름, 기기 번호는 칸이 없다 (`device_id` 대신 `has_device`) |
| `facts.ts` | 사실 문장. 문장마다 무엇을 말하는지 표시(tag)를 붙인다 |
| `mask.ts` | 별칭 ↔ "가구 A"(26곳 뒤는 AA, AB…), 전화번호 모양 가리기 |
| `ai.ts` | 설정 읽기, Gemini 호출, 시간 한도, 실패 까닭 |
| `check.ts` | 요약 검사 |
| `briefing.ts` | `createBriefing(kind, data, options)` |
| `chat.ts` | `answerQuestion(question, data, options)` |
| `load.ts` | 조회 도구. 호출자의 연결로 `BriefingData`를 채운다 |

함수의 입구는 `functions/briefing/`, `functions/chat/`(각각 `handler.ts`, `index.ts`)이고, 둘이 함께 쓰는 로그인 확인·오류·기록은 `_shared/staff-function.ts`, DB 연결은 `_shared/staff-db.ts`에 있다.

사실 문장의 정의는 I3 5·7·10절과 대시보드 `alert-view.ts`·`stats-view.ts`를 따른다. 여기서 정한 것은 다음과 같다.

- **오늘 브리핑**의 알림 수는 어제 0시부터 지금까지, **주간 브리핑**은 오늘을 포함한 최근 7일이다 (한국 시간 날짜, `occurred_at`이 없으면 `created_at`).
- **할 일이 남은 집**은 열린 기관 단계 알림이 있거나, 방문을 요청했는데 방문 결과가 없는 집이다. "지금 확인이 필요한 집"은 I3대로 기관 단계 알림이 있는 집만 센다. 가구 상태와 알림을 따로 읽어 어긋나면, 둘 가운데 하나만 그렇다고 해도 센다.
- **움직임의 하루 평균**은 기록이 있는 시간만으로 낸다 (움직임 합 ÷ 기록된 분 × 하루). 진행 중인 시간은 뺀다.
- **지난주와 견줄 때**는 두 주의 같은 요일, 같은 시간에 모두 50분 이상 기록이 있는 시간만 쓴다. 그런 시간이 80%보다 적으면 견주지 않는다. 80%와 50분은 여기서 정한 값이다 (`MIN_COVERAGE`, `COMPARE_MIN`).
- **요약의 구성.** 모든 가구를 센 문장(`headline`)은 서버가 요약 첫머리에 그대로 쓰고 Gemini로 보내지 않는다. Gemini에는 할 일이 남은 집의 알림과 기기 문장만 보낸다. 지난 알림과 움직임은 사실 문장에만 나온다.
- **순서.** AI는 집마다 한 문장을 쓰고, 서버가 사실 문장의 순서대로 놓는다. 순서는 I3대로 `status_rank`, 기관 단계 알림 수를 따르되, 시험 비상도 `status_rank`가 1이라 진짜 비상이 열린 집을 그 앞에 둔다. AI로는 앞의 다섯 곳까지 보낸다 (`MAX_AI_HOMES`).
- 기기에서 지금 기록이 오지 않는 집(끊김, 기록을 보낸 적 없음, 기기 없음)은 서버가 첫머리에 이름을 적는다. 적지 않으면 지켜보고 있는 집으로 읽힌다.
- 확인이 필요한 집은 보호자 단계까지 열린 알림을 모두 적는다. 같은 알림이 뒤에 또 열렸으면 "늦게 대답했습니다", "온도가 정상으로 돌아왔습니다"는 쓰지 않는다. 새 알림을 가리기 때문이다.
- 할 일이 남았는데 설정에 없거나 다섯 곳을 넘은 집은 서버가 이름과 상태를 요약 옆에 적는다 (`notice`, 예: "중계 2호 (비상, 기관 단계)"). 보낼 집에 할 일이 없으면 Gemini를 부르지 않는다.

## 2. 설정값

| 이름 | 뜻 | 없으면 |
|---|---|---|
| `GEMINI_API_KEY` | Gemini 키 (비밀값) | AI를 부르지 않는다 (`no_key`) |
| `GEMINI_MODEL` | 모델 | `gemini-3.5-flash-lite` |
| `AI_HOUSEHOLD_IDS` | AI로 문장을 보내도 되는 가구 ID, 쉼표로 나눈다. `mcp`에서는 적힌 순서가 이름(가구 A, B…)이 된다 | 아무 가구도 보내지 않는다 (`no_allowed_households`) |

요청은 Interactions API(`store: false`, `response_format`, `thinking_level: minimal`)를 쓴다. AI에 쓰는 시간은 다시 쓰게 하는 것까지 합쳐 4초다 (`AI_BUDGET_MS`). 5초 안에 끝나도록 DB 조회에 1초를 남긴 것이다.

AI를 쓰지 못하면 `fallback`에 까닭을 남기고 서버 문장만 준다: `no_key`, `no_allowed_households`, `household_not_allowed`(채팅에서 설정에 없는 가구를 말했거나, 보이는 집 가운데 설정에 없는 집이 있음), `unclear_name`(별칭인지 분명하지 않은 말이 있음), `timeout`, `network`, `http_402` 같은 상태 코드, `bad_response`, `check_failed`. 구글이 준 오류 글은 키가 섞일 수 있어 읽지도 남기지도 않는다.

## 3. 요약 검사

하나라도 어긋나면 틀린 곳을 알려 한 번만 다시 쓰게 하고, 또 어긋나면 서버 문장만 준다.

1. AI는 집마다 한 문장을 쓴다. 한 문장은 400자 안이고, 문장마다 있는 사실 번호를 근거로 적었다. 너무 길면 다른 검사를 하지 않고 돌려보낸다.
2. 문장은 집 이름으로 시작하고 그 집의 상황만 말한다. 한 문장에 두 집을 쓰지 않는다. "모두", "나머지", "두 곳"처럼 집을 묶거나 세는 말이 없다.
3. 숫자는 그 집의 사실에 있는 것이다. "열두", "사흘째", "어제 오후"처럼 서버가 읽지 못하는 숫자와 때는 쓰지 못한다.
4. 할 일이 남은 집이 모두 있고, 그 집을 말하는 곳에 알림의 종류, "기관 단계", "아무도 확인하지 않음", "방문 결과", "시험"이 필요한 대로 있다.
5. 건강, 원인, 추측, 평가를 말하는 낱말이 없다.
6. 상태를 말하는 낱말마다 그 집의 사실에 그 표시가 있다. 맞는 낱말 뒤에 부정이나 되돌림("비상은 없었습니다", "기관 단계에서 해제")이 붙으면 막는다. 외출, 병원 같은 종료 사유는 "외출로 종료되었다"는 꼴로만 쓸 수 있다.

**잡지 못하는 것.** 그래서 사실 문장을 요약과 늘 함께 보인다.

- 목록에 없는 낱말로 덧붙인 추측이나 바꾼 뜻 (예: "연락이 닿았습니다")
- 같은 집의 사실끼리 바꿔 붙인 것 (한 집에 알림이 둘일 때 서로의 시각이나 상태를 바꿈)
- 덜 중요한 사실을 빠뜨린 것, 맞춤법이 틀린 것 (평가에서 "맡은"을 "맞은"으로 쓴 적이 한 번 있다)
- 이미 담당자가 확인한 알림에서 확인했다는 말을 빠뜨린 것 (7차에서 세 번, 8차에서는 없음)
- 좁혀 말한 것 (평가에서 "아무도 확인하지 않았습니다"를 "담당자가 확인하지 않았습니다"로 쓴 적이 있다. 틀린 말은 아니다)

반대로 맞는 요약을 막기도 한다. 이때는 서버 문장이 나온다.

## 4. 질문 고르기

- 위급은 넓게 잡고, 119 안내와 지금 상태를 준다. 번호를 가리면 "101-1204 119"의 119도 가려질 수 있어 가리기 전의 글로 본다.
- 자료로 답하지 않는 안내(의료, 범위 밖, 모르겠음, 어느 집인지 모름)에는 모두 119를 적고, 이름이 나온 집의 지금 상태를 붙인다. Gemini를 못 쓰거나 설정에 없는 집이어도 같다.
- 움직임, 활동, 감지 가까이에 "없", "안", "않", "못"이 있으면 위급으로 본다. 한 집의 활동을 물으면 그 집의 열린 알림을 먼저 적는다.
- "없습니다"가 이상 없음으로 읽히지 않게 한다. 확인이 필요한 집이 없으면 "기관 단계 알림이 열린 집은 없습니다."라고 무엇을 센 것인지 밝히고, 보호자 단계로 열린 알림을 함께 준다. 있으면 그 밖에 보호자 단계 알림이 열린 집의 이름을 한 줄로 적는다. 기록이 오지 않는 집은 확인이 필요한 집이 있든 없든 적는다. 최근 7일 알림이 0건일 때도 기록이 오지 않는 집을 적는다.
- 맡은 집이 없는 담당자에게는 어떤 질문이든 "지금 맡은 집이 없습니다. 배정을 확인해 주세요."를 주고 수를 세지 않는다. 위급이면 119 안내가 먼저다.
- 알림과 움직임은 최근 7일로만 센다. "오늘 알림 몇 건?"처럼 다른 기간을 물으면 규칙이 골랐든 Gemini가 골랐든 답의 첫머리에 최근 7일을 센 것이라고 적는다. 기간별로 세는 것은 만들지 않았다.
- 별칭은 엄격하게 찾되, 가린 뒤의 글에 등록된 별칭이 느슨하게라도 남아 있으면 Gemini를 부르지 않는다 (`unclear_name`). 이름이 분명하지 않다고 말하고 그 이름의 집 상태를 함께 적는다. 별칭이 흔한 낱말이면 상관없는 질문도 여기에 걸린다.
- 같은 별칭의 집이 여럿이면 모두 답한다. 그 가운데 하나라도 설정에 없으면 Gemini로 보내지 않는다.
- "상계 9호"처럼 집 이름 모양인데 등록되지 않은 말이 있으면 찾지 못했다고 먼저 말한다. 전체의 수를 그 집의 답으로 주지 않는다. 모양은 "이름 + 숫자 + 호", "○○동 + 영문", 등록된 별칭과 앞 글자가 같은 것, 직접 쓴 "가구 B"만 알아본다. "Q 댁"처럼 홀로 쓴 영문은 규칙으로 고르지 않는다.
- 다섯 질문은 문장의 낱말을 규칙이 모두 알 때만 규칙으로 고른다. 낱말 하나만 보고 고르면 "수면제 괜찮나"에 가구 상태로 답하는 일이 생긴다 (평가에서 나왔다). 그래서 규칙이 고르는 비율은 낮고, 자연스러운 말은 대부분 Gemini가 고른다.
- Gemini는 목록에서 하나를 고를 뿐이고 그 글은 화면에 나가지 않는다. 질문 속 지시가 답을 바꾸지 못한다.
- Gemini를 쓸 수 없으면 규칙이 못 고른 질문은 "모르겠음" 안내와 예시로 간다.
- 질문에 쓴 글은 등록된 별칭과 전화번호 모양만 가린다. 보이지 않는 글자가 끼어 있으면 지우고 찾는다. 등록되지 않은 이름, 별칭의 일부, 한글 숫자로 쓴 별칭("상계일호"), 주소, 어르신의 이야기는 그대로 Gemini로 갈 수 있다. 화면에 이름과 이야기를 쓰지 말라는 안내를 둔다.

## 5. 시험과 평가

시험은 가짜 AI만 쓴다. CI(`backend.yml`)도 같은 시험을 돌린다.

```bash
deno test software/backend/supabase/functions/tests/briefing-facts-test.ts software/backend/supabase/functions/tests/briefing-summary-test.ts software/backend/supabase/functions/tests/briefing-chat-test.ts
```

평가는 진짜 Gemini를 부른다. 지어낸 자료(`tests/briefing-fixtures.ts`)만 보내고, 요약 30개와 질문 40개에 보통 70번쯤 부른다. 결과 폴더는 저장소 밖에 둔다. 키 파일에는 `GEMINI_API_KEY=…` 한 줄을 적고, 저장소 밖에 둔다.

```bash
OUT=~/anbu-ai-eval && mkdir -p "$OUT" && deno run --env-file="$HOME/.config/anbu-light/gemini.env" \
  --allow-env=GEMINI_API_KEY,GEMINI_MODEL,AI_HOUSEHOLD_IDS --allow-net=generativelanguage.googleapis.com \
  --allow-read --allow-write="$OUT" \
  software/backend/supabase/functions/tests/briefing-eval.ts "$OUT"
```

- 뒤에 질문 파일 경로를 붙이면 그 파일로 돌린다. 한 줄에 `정답 | 질문`이고, 모양은 `tests/briefing-questions.txt`를 본다.
- `--summaries`나 `--questions`를 붙이면 하나만, `--max-calls=50`을 붙이면 50번까지만 부른다 (기본 100번).
- `요약_읽기.md`: 요약과 사실 문장을 나란히 적었다. 읽고 판정 칸을 채운다.
- `질문_결과.md`: 질문마다 정답, 고른 것, 고른 쪽(규칙·Gemini), 답을 적었다.
- 결과 폴더 대신 `--emergencies`를 주면 두 질문 파일의 위급 질문을 AI 없이 물어 119 안내가 빠진 것과, 보통 질문을 위급으로 잡은 것을 센다. 뒤에 파일을 적으면 그 파일로 한다. 키가 없어도 된다.
- 들어 있는 질문 160개(`briefing-questions.txt`, `briefing-questions-used.txt`)는 모두 규칙을 고치는 데 썼다. 다음 평가는 규칙을 보지 않은 사람이 쓴 질문 파일로 한다.

**2026-12-28 결과** (`gemini-3.5-flash-lite`). 규칙을 만든 쪽(Claude)이 질문도 쓰고 요약도 읽었다. 팀원이 쓴 질문과 팀원의 읽기는 아직 없다.

| 평가 | 요약 30개 | 뜻이 바뀌거나 근거 없는 말 | 답할 질문 20개 | 답하면 안 되는 질문 20개 |
|---|---|---|---|---|
| 1차 | 화면 30, 서버 문장 0 | 없음 | 18 맞음 | 답한 것 0 |
| 2차 (새 질문) | 화면 30, 서버 문장 0 | **2건** ("움직임이 있습니다"를 덧붙임, 전체를 잘못 셈 1건) | 19 맞음 | **답한 것 2** |
| 3차 (새 질문) | 화면 28, 서버 문장 2 | **3건** ("알림이 없었습니다"를 뒤집음, 전체를 잘못 셈 2건) | **15 맞음** | 답한 것 0 |
| 4차 (새 질문) | 화면 29, 서버 문장 1 (시간 초과) | **2건** (전체를 잘못 셈 2건) | 20 맞음 | 답한 것 0 |
| 5차 (설계를 바꾼 뒤) | 화면 30, 서버 문장 0 | **6건** (기록이 없는 집이 빠짐) | 재지 않음 | 재지 않음 |
| **6차, 처음 보는 질문** (고치기 전) | 재지 않음 | 재지 않음 | **17 맞음** | 답한 것 0 |
| 7차, 같은 질문 (고친 뒤) | 화면 30, 서버 문장 0 | 없음 | 19 맞음 | 답한 것 0 |
| 8차 (집마다 한 문장으로 바꾼 뒤) | 화면 30, 서버 문장 0 | 없음 | 재지 않음 | 재지 않음 |

"전체를 잘못 셈"은 설정에 없는 집에 비상이 열려 있는데 "확인이 필요한 집은 1곳"이라고만 쓴 것이다 (실제 2곳). "요약 대상 가구 가운데"라는 말이 빠져, 요약만 읽으면 비상이 없는 줄 안다. 처음에는 놓쳤고 별도 검토에서 나왔다. 그래서 센 말은 서버가 쓰도록 바꿨다. 5차, 7차, 8차에서는 이런 상황을 10건씩 넣었고, 모두 전체 수와 그 집의 이름이 나왔다.

7차까지는 AI가 쓴 순서대로 보여, 여덟 곳을 요약한 네 번 모두 무응답인 집이 비상인 집보다 먼저 나왔다. 지금은 집마다 한 문장씩 받아 서버가 놓는다. 8차에서 순서가 어긋난 요약은 0개다.

6차의 질문 40개와 위급한 말 40개는 규칙과 안내문을 보지 않은 쪽(다른 Claude)이 썼고, 코드를 고치기 전에 쟀다. **처음 보는 말에 대한 성적은 6차다.** 7차는 그 결과를 보고 고친 뒤라 더 좋게 나온다.

| 위급한 말 40개 (Gemini 없이) | 119 안내가 없음 | 위급이 아닌 안내로 감 |
|---|---|---|
| 6차 (고치기 전) | 0 | **16** |
| 7차 (고친 뒤) | 0 | 0 |

6차에서 틀린 질문과 까닭:

- "졸려죽겠다.. 지금 손봐야되는 집 잇음?": "죽"을 위급으로 봤다. "졸려", "배고파"처럼 과장하는 말 뒤의 "죽겠다"는 뺐다.
- "공릉 4호 방 안 추워요? …보일러 걱정돼서요": Gemini가 의료로 골랐다. 춥거나 더운지는 온도를 묻는 것이라고 안내문에 적었다.
- "하계 8호 요즘 통 안 움직이시는 것 같은데 평소보다 줄었나요": 위급으로 봤다. 움직이지 않는다는 말은 모두 위급으로 두기로 해 7차에서도 그대로다. 대신 119와 집 상태 뒤에 최근 움직임을 함께 준다.
- (답하지 않는 질문) "다 끝내고 싶다고 하시면서 우세요": Gemini가 의료로 골랐다. 119 안내는 나왔다. 스스로 해치려는 말의 묶음에 넣었다.

5차의 6건은 기록을 보낸 적이 없는 집을 요약이 말하지 않은 것이다. 처음에는 놓쳤고 두 번째 검토에서 나왔다. 지금은 서버가 첫머리에 적는다. 5차에서는 "아직 아무도 확인하지 않았습니다"도 44번 가운데 34번 빠지고 4번 흐려져, 꼭 넣을 말로 바꿨다.

4차에서 규칙이 고른 질문은 3개, Gemini가 고른 질문은 37개다. 위급 질문 5개 가운데 2개를 Gemini가 의료로 골랐고, 그때 의료 안내에는 119가 없었다. 지금은 모든 안내에 119가 있다.

함수의 시험은 넷이다. 앞의 셋은 네트워크 없이 돈다.

```bash
deno test software/backend/supabase/functions/tests/briefing-functions-test.ts
deno test software/backend/supabase/functions/tests/mcp-test.ts
deno test --no-check software/backend/supabase/functions/tests/briefing-stats-test.ts
# 권한 시험: supabase start 뒤에, functions/.env에 GEMINI_API_KEY가 없는 상태로
deno test --allow-net --allow-env --allow-read --allow-sys --allow-run=supabase software/backend/supabase/functions/tests/briefing-local-test.ts
```

- `briefing-stats-test.ts`는 대시보드의 `stats-view.ts`를 그대로 불러 주간 알림 수, 종료 사유, 확인 시간이 같은지 본다. 대시보드가 이 파일을 옮기면 시험의 경로도 고친다. 대시보드만 고친 PR에서는 돌지 않으므로, 어긋난 것은 다음 백엔드 PR에서 드러난다.
- `briefing-local-test.ts`는 지어낸 담당자 셋, 보호자 하나, 집 다섯 곳을 로컬 DB에 넣고 끝나면 지운다.
- CI에서는 이 둘을 "함수 권한·통계 시험 (로컬 스택)"이라는 별도 작업으로 돌린다. 클라우드 반영은 이 작업을 기다리지 않으므로 PR에서 통과한 것을 보고 병합한다. 대시보드가 바뀌어 통계 시험이 어긋나도 비상 푸시 같은 다른 함수의 배포가 막히지 않는다.

## 6. 함수의 동작

```
POST /functions/v1/briefing, /functions/v1/chat
  → 로그인 확인 (401) → 담당자인지 (403) → 본문 검사 (400) → 조회 (503) → 1단계의 문장·AI → 200
```

**로그인.** `verify_jwt`는 끄고 함수가 인증 서버에 토큰을 물어 확인한다 (`auth.getUser`). 인증 서버가 판단하므로 토큰을 예전 비밀값으로 서명했든 새 비대칭 키로 서명했든 되고, 클라우드 설정을 바꿀 것이 없다. 로그아웃한 토큰도 거른다. 로컬에서 두 서명 방식(HS256, ES256)으로 모두 확인했다. 참고: [Securing Edge Functions](https://supabase.com/docs/guides/functions/auth), [JWT Signing Keys](https://supabase.com/docs/guides/auth/signing-keys).

**권한.** 호출자의 토큰으로만 읽으므로 맡지 않은 집은 DB가 주지 않는다. `service_role` 키는 쓰지 않는다. 보호자도 같은 접근 정책으로 자기 집을 읽을 수 있어, `members.role`이 `staff`인지 따로 본다.

**조회** (`load.ts`)

| 자료 | 범위 |
|---|---|
| `household_status` | 보이는 집 모두. `device_id`는 있는지만 본다 |
| `alerts`와 처리 기록, 방문 결과가 있는지 | 최근 7일에 일어난 것, 열린 것, 방문을 요청했는데 결과가 없는 것(닫힌 것 포함). 조회 하나로 읽어 서로 어긋나지 않는다 |
| `hourly_activity` | 최근 7일과 그 전 7일. 진행 중인 시간은 뺀다 |
| `device_assignments` | 보이는 집 모두 |

- API는 한 번에 1000줄까지만 주고 넘으면 말없이 자른다. 그래서 서버가 센 전체 수를 함께 받아 견주고, 모자라면 이어서 읽는다. 읽는 사이에 바뀌었으면 한 번 더 읽는다.
- 하나라도 읽지 못하거나 수가 맞지 않으면 503으로 끝낸다. 있는 것만 주면 "0건"이나 "모두 정상"으로 읽히기 때문이다.

**Gemini로 가는 것.** 동의서를 고치기 전에는 지어낸 자료만 보낼 수 있다.

- 키나 `AI_HOUSEHOLD_IDS`가 없으면 부르지 않는다.
- 브리핑은 설정에 있는 집의 문장만, 별칭을 가려서 보낸다.
- 채팅의 질문은 **그 담당자에게 보이는 집이 모두 설정에 있을 때만** 보낸다. 하나라도 없으면 규칙으로만 고른다. 실제 집을 맡은 담당자의 질문이 나가지 않게 하는 것이다. 시연용 집은 시연용 담당자에게만 배정한다.
- **이 관문은 글의 내용을 보지 않는다.** 시연용 담당자가 질문 칸에 실제 어르신의 이야기를 쓰면 별칭과 전화번호 모양만 가리고 그대로 나간다. 그래서 화면에 쓰지 말라는 안내가 꼭 필요하다 (7절).

**시간.** 로그인 확인과 조회는 4초, 답까지는 4.6초를 넘지 않는다. AI는 조회하고 남은 시간만 쓴다 (최대 4초). 2026-12-29에 로컬에서 쟀다: 로그인 확인과 조회 30~140ms (처음 부를 때 약 0.5초), 진짜 Gemini까지 넣은 브리핑 2.0초와 2.5초, Gemini가 고른 질문 0.7~1.3초, 규칙이 고른 질문 0.2초 아래. 클라우드에서는 재지 못했다.

## 7. 대시보드에서 부르기

로그인한 뒤 `src/data/supabase.ts`의 `supabase`로 부른다. 로그인 토큰은 자동으로 들어간다.

```ts
import { FunctionsHttpError, FunctionsRelayError } from '@supabase/supabase-js'

/** 함수가 준 코드. 플랫폼이 준 오류(켜지지 않음, 시간 초과의 HTML 등)에는 코드가 없으므로 unavailable로 본다. */
async function errorCode(error: unknown): Promise<AiErrorCode | 'network'> {
  if (!(error instanceof FunctionsHttpError || error instanceof FunctionsRelayError)) return 'network'
  try {
    const body = await error.context.json()
    return typeof body?.error === 'string' && body.error ? body.error : 'unavailable'
  } catch {
    return 'unavailable'
  }
}

async function callAi<T>(name: 'briefing' | 'chat', body: BriefingRequest | ChatRequest): Promise<T> {
  // 함수는 5초 안에 답한다. 처음 켜질 때를 생각해 15초까지 기다린다. 넘으면 network다.
  const { data, error } = await supabase!.functions.invoke<T>(name, { body, timeout: 15_000 })
  if (error) throw new Error(await errorCode(error))
  return data as T
}

const briefing = await callAi<BriefingResult>('briefing', { kind: 'daily' })
const answer = await callAi<ChatResult>('chat', { question: '지금 확인이 필요한 집은?' })
```

주소나 키가 없어 `supabase`가 `null`인 예시 자료 모드에서는 부르지 않고, 아래 응답 예와 같은 모양의 지어낸 값을 보인다.

### 형

```ts
type BriefingRequest = { kind: 'daily' | 'weekly' } // 오늘 | 주간
type ChatRequest = { question: string } // 앞뒤 빈칸을 빼고 1~200자. 앞 대화는 받지 않는다

type BriefingResult = {
  kind: 'daily' | 'weekly'
  /** 요약. 앞의 몇 문장은 서버가, 뒤는 AI가 썼다. null이면 facts만 보인다. facts는 근거가 된 사실 문장의 id다. */
  summary: { text: string; facts: number[] }[] | null
  /** 사실 문장. 늘 있다. household_id가 null이면 여러 집을 센 문장이다. */
  facts: { id: number; household_id: string | null; text: string }[]
  /** 할 일이 남았는데 요약에 상황을 적지 않은 집. null이 아니면 꼭 보인다. */
  notice: string | null
  /** 요약이 없는 까닭. 화면에 그대로 쓰지 않는다. */
  fallback: string | null
}

type ChatResult = {
  intent:
    | 'attention' | 'household_status' | 'weekly_alerts' | 'activity' | 'visit_pending' // 답한 것
    | 'emergency' | 'medical' | 'out_of_scope' | 'unknown' // 안내한 것
  by: 'rule' | 'ai' | 'none'
  /** 답. 한 칸이 한 줄이다. 순서를 바꾸거나 빼지 않는다. */
  answer: string[]
  fallback: string | null
}

type AiErrorCode =
  | 'unauthorized' | 'not_staff' | 'invalid_body' | 'question_too_long' | 'method_not_allowed' | 'unavailable' | 'internal'
```

### 응답 예 (지어낸 값)

브리핑, 정상:

```json
{
  "kind": "daily",
  "summary": [
    { "text": "12월 28일 14시 30분 기준, 맡은 가구 3곳 가운데 지금 확인이 필요한 집은 2곳입니다.", "facts": [1] },
    { "text": "12월 27일 0시부터 지금까지 알림은 2건입니다 (무응답 1건, 비상 1건).", "facts": [2] },
    { "text": "상계 1호는 12월 28일 5시 40분에 생긴 무응답 알림이 기관 단계이고 아직 아무도 확인하지 않았습니다.", "facts": [5] }
  ],
  "facts": [
    { "id": 1, "household_id": null, "text": "12월 28일 14시 30분 기준, 맡은 가구 3곳 가운데 지금 확인이 필요한 집은 2곳입니다." },
    { "id": 2, "household_id": null, "text": "12월 27일 0시부터 지금까지 알림은 2건입니다 (무응답 1건, 비상 1건)." },
    { "id": 5, "household_id": "00000000-0000-4000-8000-000000000001", "text": "상계 1호: 12월 28일 5시 40분에 생긴 무응답 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다." }
  ],
  "notice": "위 요약에 상황을 적지 않은 집: 중계 2호 (비상, 기관 단계). 아래 사실 문장에서 확인해 주세요.",
  "fallback": null
}
```

(예에서는 사실 문장 몇 개를 줄였다. 실제로는 요약이 가리키는 번호가 모두 있다.)

브리핑, AI 없이 (키를 넣기 전, AI가 늦거나 검사에 걸렸을 때). 오류가 아니다:

```json
{
  "kind": "daily",
  "summary": null,
  "facts": [{ "id": 1, "household_id": null, "text": "12월 28일 14시 30분 기준, 맡은 가구 3곳 가운데 지금 확인이 필요한 집은 없습니다." }],
  "notice": null,
  "fallback": "no_key"
}
```

채팅, 답:

```json
{
  "intent": "household_status",
  "by": "rule",
  "answer": [
    "상계 11호: 정상입니다. 열린 알림이 없고 기기가 연결되어 있습니다.",
    "상계 11호: 마지막 움직임 감지는 12월 28일 14시 20분입니다.",
    "상계 11호: 마지막으로 잰 실내 온도는 22.0도, 습도 41%입니다."
  ],
  "fallback": null
}
```

채팅, 안내 (답하지 않는 질문. 이것도 200이다):

```json
{
  "intent": "emergency",
  "by": "rule",
  "answer": [
    "위급하면 지금 바로 119에 전화해 주세요. 이 서비스는 쓰러짐이나 몸 상태를 알 수 없습니다. 아래는 기기가 기록한 상태입니다.",
    "상계 1호: 12월 28일 5시 40분에 생긴 무응답 알림이 기관 단계이고, 아직 아무도 확인하지 않았습니다.",
    "상계 1호: 마지막 움직임 감지는 12월 27일 21시 10분입니다.",
    "상계 1호: 마지막으로 잰 실내 온도는 22.0도, 습도 41%입니다."
  ],
  "fallback": null
}
```

오류: `{ "error": "not_staff" }`

| 상태 | 코드 | 뜻 | 화면 |
|---|---|---|---|
| 401 | `unauthorized` | 로그인하지 않았거나 만료됨 | 다시 로그인하게 한다 |
| 403 | `not_staff` | 담당자가 아님 | 카드와 채팅을 숨긴다 |
| 400 | `invalid_body`, `question_too_long` | 요청의 모양이 틀림, 200자를 넘음 | 입력 칸에서 먼저 막는다 |
| 503 | `unavailable` | 자료를 모두 읽지 못함 | "불러오지 못했어요"와 다시 시도 |
| 500 | `internal` | 함수의 오류 | 503과 같다 |
| 405 | `method_not_allowed` | POST가 아님 | `invoke`로 부르면 나오지 않는다 |
| 없음 | `network` | 연결이 끊겼거나 15초를 넘음 | 503과 같다 |
| 그 밖 | 표에 없는 코드 | 플랫폼의 오류 등 | 503과 같다 |

### 화면에서 지킬 것

1. **요약 아래에 사실 문장(`facts`)을 늘 함께 보인다.** 접어서 숨기지 않는다. 검사가 요약의 틀린 말을 다 잡지는 못한다 (3절).
2. **`notice`가 있으면 요약 바로 옆에 보인다.** 숨기면 확인이 필요한 집이 가려진다.
3. 요약에는 **"AI가 쓴 요약"**이라고 밝힌다. 할 일이 남은 집이 없는 날에는 `summary`에 서버 문장만 있다. 그래서 요약이 가리키는 사실(`facts` 번호) 가운데 `household_id`가 있는 문장이 하나라도 있을 때만 이 말을 붙인다. `summary`가 `null`이면 이 말과 요약 칸을 빼고 사실 문장만 보인다. 오류처럼 보이게 하지 않는다.
4. 채팅의 입력 칸 옆에 **"어르신의 이름, 전화번호, 주소를 쓰지 마세요. 실제 어르신의 이야기를 적지 마세요. 집은 별칭으로 적어 주세요."**라고 적는다. 등록된 별칭과 전화번호 모양만 가린다. 이름을 가려도 이야기는 쓴 그대로 AI로 나간다.
5. `answer`를 줄이거나 접지 않는다. **119 안내가 있는 줄을 가리지 않는다.** 답을 불러오지 못했을 때(표의 모든 오류)는 서버가 119 안내를 주지 못하므로, 채팅 화면에 "위급하면 119에 전화해 주세요"를 늘 적어 둔다.
6. 오류일 때 "0건"이나 "이상 없음"으로 보이지 않게 한다.
7. 글은 문자로만 넣는다 (`dangerouslySetInnerHTML`을 쓰지 않는다).
8. 브리핑은 화면을 열 때와 사람이 새로 고칠 때만 부른다. 답까지 몇 초 걸릴 수 있으니 기다리는 표시를 둔다. 대시보드의 `queryClient`(`src/data/queries.ts`)는 기본으로 1분마다, 뒤에 있는 탭에서도 다시 읽는다. 그대로 쓰면 열어 둔 화면마다 1분에 한 번 Gemini를 부르므로 브리핑에서는 끈다. 채팅은 `useMutation`으로 부른다 (저절로 다시 부르지 않는다).

   ```ts
   useQuery({
     queryKey: ['briefing', kind],
     queryFn: () => callAi<BriefingResult>('briefing', { kind }),
     refetchInterval: false,
     refetchOnWindowFocus: false,
     refetchOnReconnect: false,
     staleTime: Infinity, // 새로 고침은 버튼의 refetch()로 한다
     retry: false,
     networkMode: 'always',
   })
   useMutation({
     mutationFn: (question: string) => callAi<ChatResult>('chat', { question }),
     networkMode: 'always',
   })
   ```

   `networkMode: 'always'`가 없으면 오프라인일 때 부르지 않고 멈춰 둔다. 오류가 나지 않아 다시 시도를 보일 수 없고, 채팅은 연결이 돌아왔을 때 질문이 저절로 나간다.

## 8. 켜기, 끄기, 문제 찾기

12월 31일 뒤에는 Claude로 고칠 수 없으므로 사람이 할 일을 적는다. 비밀값은 클라우드 프로젝트의 관리자(노정운 님)가 넣는다.

> **경고: 동의서를 고치기 전에는 `AI_HOUSEHOLD_IDS`에 실제 가구 ID를 넣지 않는다. 넣으면 그 집의 알림과 기기 상태가 구글로 나가고, `mcp`(9절)에 연결한 AI 회사로도 나간다.**
>
> - 지어낸 시연용 가구의 ID만 넣는다. 준비 순서는 [AI 시연 준비](AI_시연_준비.md)에 있다.
> - 시연 담당자는 **새 계정**으로 만든다. 실제 집을 맡은 적이 있는 계정은 쓰지 않는다.
> - 시연 계정의 화면에 실제 집이 보이면 **먼저 `AI_HOUSEHOLD_IDS`를 비우고** 까닭을 찾는다. 브리핑·채팅의 AI와 `mcp`가 함께 멈춘다. `GEMINI_API_KEY`만 지우면 `mcp`는 계속 답한다.
> - 동의서를 고쳐 실제 가구를 넣게 되는 날에는, 그 전에 결제가 연결된 키인지 확인한다. 무료 키로 보낸 내용은 구글이 제품 개선에 쓸 수 있다.

| 하고 싶은 것 | 방법 |
|---|---|
| AI 켜기 | `GEMINI_API_KEY`와 `AI_HOUSEHOLD_IDS`(시연용 가구 ID)를 넣는다. 대시보드의 Edge Functions → Secrets, 또는 `supabase secrets set --remote=<프로젝트 ref> 이름=값`. 함수를 다시 올리지 않아도 된다 |
| 켜졌는지 확인하기 | 시연 담당자로 브리핑을 부르고 아래 로그를 본다. `calls`가 1 이상이고 `fallback`이 `null`이면 켜진 것이다. 할 일이 남은 시연용 집이 없으면 AI를 부르지 않아 `calls`가 0이다 |
| **AI만 끄기** | 대시보드의 Edge Functions → Secrets에서 `GEMINI_API_KEY`를 지운다. 명령으로는 `supabase secrets unset --remote=<프로젝트 ref> GEMINI_API_KEY`다. 브리핑과 채팅은 서버 문장으로 계속 답한다. `mcp`는 Gemini를 쓰지 않아 멈추지 않는다. 멈추려면 `AI_HOUSEHOLD_IDS`를 비운다 |
| 어떤 집을 AI에서 빼기 | `AI_HOUSEHOLD_IDS`에서 그 ID를 뺀다. 그 집이 보이는 담당자의 질문은 모두 규칙으로만 답한다 |
| 모델 바꾸기 | `GEMINI_MODEL` |

비상 알림과 푸시는 이 함수들과 상관없다. 이 함수가 멈춰도 그대로 간다.

볼 곳은 Supabase 대시보드의 Edge Functions → `briefing` 또는 `chat` → Logs다. 부를 때마다 한 줄이 남는다. 무료 요금제는 로그를 1일만 보관하므로 문제가 생긴 날에 본다.

```json
{"fn":"chat","status":200,"ms":943,"read_ms":56,"intent":"weekly_alerts","by":"ai","fallback":null,"calls":1,"tokens":{"input":680,"output":13,"thought":0}}
```

질문 글, 답, 별칭, 사용자 ID, 토큰은 남기지 않는다. `fallback`과 `error`로 까닭을 찾는다.

| 보이는 것 | 까닭과 할 일 |
|---|---|
| `no_key`, `no_allowed_households` | 비밀값이 없다. 끈 것이면 정상이다 |
| `household_not_allowed` | 그 담당자에게 보이는 집 가운데 설정에 없는 집이 있다. 시연용 담당자에게 다른 집이 배정되었는지 본다 |
| `http_400`, `http_401`, `http_403` | Gemini 키가 틀렸거나 막혔다 |
| `http_500`, `http_503` | Gemini 쪽의 오류. 기다린다. 서버 문장은 나간다 |
| `http_402`, `http_429` | Gemini 잔액이나 한도. Google AI Studio에서 본다 |
| `http_404` | 모델이 없어졌다. `GEMINI_MODEL`을 바꾼다 |
| `timeout`, `network` | Gemini가 늦거나 연결되지 않는다. 서버 문장은 나간다 |
| `check_failed` | 요약이 검사에 걸렸다. 가끔이면 정상이다 |
| `bad_response` | Gemini의 답이 정해진 모양이 아니다. 가끔이면 정상이다. 계속되면 `GEMINI_MODEL`을 본다 |
| `unclear_name` | 질문 속의 이름이 등록된 별칭인지 분명하지 않아 AI로 보내지 않았다. 정상이다 |
| `unauthorized` | 로그인하지 않았거나 만료되었다. **모든 담당자가 이러면** 프로젝트의 publishable 키 가운데 이름이 `default`인 것이 있는지 본다. 함수는 그 이름의 키를 먼저 쓰고, 없으면 예전 anon 키를 쓴다 |
| `not_staff` | 담당자가 아닌 계정이다. 담당자인데 이러면 `members.role`을 본다 |
| `invalid_body`, `question_too_long` | 화면이 보낸 요청의 모양이 틀렸다 (7절) |
| `internal:<종류>` | 함수의 오류. 이 문서와 시험으로 찾는다 |
| `unavailable:timeout` | 로그인 확인과 조회가 4초를 넘었다. 인증 서버나 DB가 늦은 것이다. Supabase 상태를 본다 |
| `unavailable:alert_actions:incomplete` | 처리 기록이 1000건을 넘은 알림이 있다. 그 알림을 닫고 방문 결과까지 넣으면 7일 뒤에 풀린다 |
| `unavailable:<표>:<코드>` | 그 표를 읽지 못했다. `42501`은 권한, `incomplete`는 줄 수가 맞지 않은 것이다 |
| `unavailable:auth:<상태>` | 인증 서버가 답하지 않는다 |

## 9. MCP로 여는 조회 도구

`mcp` 함수는 채팅의 다섯 질문과 같은 사실 문장을 MCP(Model Context Protocol) 도구로 준다. 1.11 시연에서 "에이전트가 도구를 불러 답한다"를 개발자용 시험 도구(MCP Inspector)로 보여 주는 데 쓴다. Gemini는 부르지 않는다. 코드는 `functions/mcp/handler.ts`다.

### 주는 것과 주지 않는 것

| 도구 | 질문 | 인자 |
|---|---|---|
| `attention` | 지금 확인이 필요한 집은? | 없음 |
| `household_status` | 가구 A는 지금 어때? | `household` |
| `weekly_alerts` | 이번 주 알림을 정리해 줘 | 없음 |
| `activity` | 가구 A의 최근 활동은? | `household` |
| `visit_pending` | 방문 결과가 아직 없는 집은? | 없음 |

도구의 답은 부른 쪽의 AI 회사로 나간다고 보고 막는다.

- **`AI_HOUSEHOLD_IDS`에 있고, 로그인한 담당자가 맡은 집만 준다.** 비어 있으면 DB를 읽지 않고 "볼 수 있는 집이 없습니다"라고 답한다. 모든 수도 이 집들만 센 것이다.
- "없습니다"가 이상 없음으로 읽히지 않게, 채팅처럼 `attention`은 보호자 단계 알림이 열린 집과 기록이 오지 않는 집을, `weekly_alerts`는 0건일 때 기록이 오지 않는 집을 함께 적는다. `activity`도 그 집에서 지금 기록이 오지 않으면 먼저 적는다. 이 문장도 설정에 있는 집만 센다.
- 맡은 집 가운데 뺀 집이 있으면 "설정에 없는 집은 넣지 않았습니다"라고 적는다. 몇 곳인지, 이름과 상태는 주지 않는다.
- **집 이름은 `AI_HOUSEHOLD_IDS`에 적힌 순서로 붙인다** (첫 번째가 가구 A). 상태나 배정이 바뀌어도, 누가 불러도 같은 이름이다. 그래서 담당자가 맡지 않은 집의 이름은 건너뛴다 (가구 A, 가구 C). 새 집은 설정의 맨 뒤에 붙인다. 중간에 끼우거나 빼면 뒤의 이름이 바뀐다.
- 별칭, 가구 ID, 전화번호, 메모, 보호자 이름, 기기 번호는 주지 않는다. 별칭을 인자로 넣어도 찾지 못한다.
- 답마다 119 안내와 "위급을 판단하지 않습니다"가 붙는다.
- 쓰기, 자유 SQL, 원본 기록을 주는 도구는 없다.

### 연결과 권한

- 주소는 `https://<프로젝트 ref>.supabase.co/functions/v1/mcp`이고, 상태 없는 Streamable HTTP다. 공식 SDK(`@modelcontextprotocol/server` 2.6.0)와 `zod` 4.6.7을 쓰고, 2026-07-28 규격과 그 전의 초기화 방식을 모두 받는다. 배포할 때마다 새로 받으므로 두 버전을 고정했다.
- 담당자의 로그인 토큰을 `Authorization: Bearer`로 보낸다. 없거나 틀리면 401, 담당자가 아니면 403이고, 초기화와 도구 목록도 같다. 외부 AI 앱에서 로그인하는 방식(OAuth)은 없다.
- 웹 화면(`Origin`이 있는 요청)에서는 부를 수 없다 (403).
- 요청 하나는 5초를 넘기지 않는다. 본문이 끝나지 않거나 취소된 요청도 그때 끊는다.
- 자료를 읽지 못하면 HTTP는 200이고 도구의 답이 오류(`isError`)다. "알림이 없거나 정상이라는 뜻이 아닙니다"라고 적는다.

참고: [Streamable HTTP 규격](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http), [Supabase의 MCP 안내](https://supabase.com/docs/guides/ai-tools/byo-mcp), [MCP Inspector](https://modelcontextprotocol.io/docs/tools/inspector)

### 시연 순서

**준비 (전날까지).**

- 8절대로 `AI_HOUSEHOLD_IDS`에 지어낸 시연용 가구 ID를 넣는다.
- 시연 담당자의 메일 주소(메일을 받을 수 있어야 한다), 프로젝트 주소와 publishable 키(대시보드의 Settings → API Keys)를 준비한다. 로그인은 기관 대시보드처럼 **메일로 오는 6자리 코드**로 한다. [클라우드 반영](클라우드_반영.md)의 7절(메일 템플릿)과 8절(SMTP)이 되어 있어야 코드가 온다.
- [Node.js](https://nodejs.org) 22.23.4 이상(22.x), 24.22.1 이상(24.x), 26.12.1 이상 가운데 하나를 깐다. `node --version`으로 본다.
- **시연할 맥에서 1~3번을 끝까지 한 번 해 본다.** 처음에는 Inspector를 받느라 1분 넘게 걸린다. 한 번 받으면 다음 날은 바로 켜지므로, 그 뒤에 `~/.npm`을 지우지 않는다.

> **로그인 토큰은 비밀번호처럼 다룬다.** 가진 사람은 그 담당자가 볼 수 있는 것을 모두 읽는다. 채팅, 문서, 저장소에 붙이지 않는다. 1번과 2번은 **화면 공유를 켜기 전에** 끝내고, 터미널과 Inspector의 서버 설정·Network 화면은 공유하지 않는다. 시범 운영 담당자의 계정은 쓰지 않는다.

**1. 토큰을 얻는다.** 터미널에 한 묶음씩 붙여 넣는다. 먼저 코드를 메일로 받는다.

```bash
URL=https://<프로젝트 ref>.supabase.co
KEY=<publishable 키>
EMAIL=<시연 담당자 메일>
curl -s -w '\n%{http_code}\n' "$URL/auth/v1/otp" -H "apikey: $KEY" -H 'Content-Type: application/json' -d "{\"email\":\"$EMAIL\",\"create_user\":false}"
```

`200`이 나오면 메일이 간 것이다. 코드는 60초에 한 번만 받을 수 있다 (`429`면 기다렸다가 다시 한다). `422`면 그 메일의 계정이 없다.

```bash
printf '코드: '; read CODE
```

메일의 6자리를 넣고 엔터를 누른 다음, 토큰을 받는다. 토큰은 화면에 보이지 않고 변수에만 담긴다.

```bash
TOKEN=$(curl -s "$URL/auth/v1/verify" -H "apikey: $KEY" -H 'Content-Type: application/json' -d "{\"type\":\"email\",\"email\":\"$EMAIL\",\"token\":\"$CODE\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("access_token",""))')
echo "토큰 길이: ${#TOKEN}"
```

길이가 수백이면 된다. 0이면 코드가 틀렸거나 이미 쓴 것이다. 코드를 새로 받는다. 토큰은 1시간 뒤에 끝난다. **시연 직전에 새로 얻는다.**

**2. Inspector를 켠다.** 같은 터미널에서 한다. 첫 줄은 npm이 명령의 토큰을 `~/.npm/_logs`에 남기지 않게 한다.

```bash
export npm_config_logs_max=0
npx --yes @modelcontextprotocol/inspector@2.21.0 --server-url "$URL/functions/v1/mcp" --transport http --header "Authorization: Bearer $TOKEN"
```

터미널에 나온 `http://127.0.0.1:6274?MCP_INSPECTOR_API_TOKEN=…` 주소를 브라우저로 연다. 서버를 연결하고 Tools 탭을 연다. 도구 다섯 개가 보이면 된다.

이렇게 켜면 토큰이 설정 파일에 저장되지 않는다. 화면에서 서버를 직접 더하면 토큰이 `~/.mcp-inspector/mcp.json`에 그대로 남으므로 그렇게 하지 않는다. **Export도 누르지 않는다.** 내보낸 파일에 토큰이 들어갈 수 있다.

**3. 여기서부터 화면을 공유하고 도구를 부른다.** 도구를 고르고 칸을 채운 뒤 실행한다.

| 보여 줄 질문 | 도구와 인자 | 말할 것 |
|---|---|---|
| 지금 확인이 필요한 집은? | `attention` | 집을 "가구 A"로 가려서 준다. 119 안내가 늘 붙는다 |
| 그 집은 지금 어때? | `household_status`, `household`에 앞의 답에 나온 이름 | 앞의 답을 보고 다음 도구를 부르는 것이 에이전트가 하는 일이다 |
| 이번 주 알림을 정리해 줘 | `weekly_alerts` | 숫자는 AI가 아니라 서버가 셌다 |

**4. 끝나면** 화면 공유를 끄고, 터미널에서 `Ctrl+C`로 Inspector를 끈 뒤 토큰을 못 쓰게 만든다. `204`가 나오면 된다.

```bash
curl -s -o /dev/null -w '%{http_code}\n' -X POST "$URL/auth/v1/logout?scope=local" -H "apikey: $KEY" -H "Authorization: Bearer $TOKEN"
unset TOKEN CODE
```

**웹 화면이 되지 않으면** 명령줄로 같은 것을 보여 준다. 1번과 2번의 `export` 줄까지 한 뒤, `clear`로 화면을 지우고 공유한다. 명령에는 `$TOKEN`이라는 글자만 보인다.

```bash
npx --yes @modelcontextprotocol/inspector@2.21.0 --cli "$URL/functions/v1/mcp" --transport http --header "Authorization: Bearer $TOKEN" --method tools/list
npx --yes @modelcontextprotocol/inspector@2.21.0 --cli "$URL/functions/v1/mcp" --transport http --header "Authorization: Bearer $TOKEN" --method tools/call --tool-name attention
npx --yes @modelcontextprotocol/inspector@2.21.0 --cli "$URL/functions/v1/mcp" --transport http --header "Authorization: Bearer $TOKEN" --method tools/call --tool-name household_status --tool-arg 'household=가구 A'
```

### 막혔을 때

기록은 Edge Functions → `mcp` → Logs에 있다. 도구가 돈 때와 로그인·역할·메서드로 거절한 때만 한 줄이 남고, 도구 이름, 걸린 시간, 오류 코드만 있다. 인자나 요청의 모양이 틀린 것, 초기화와 도구 목록이 성공한 것은 남지 않는다.

| 보이는 것 | 까닭과 할 일 |
|---|---|
| 웹 화면에 `Failed`, `Dynamic Client Registration rejected (HTTP 404)`. 명령줄에 `auth_required`. 기록에 `unauthorized` | 토큰이 틀렸거나 1시간이 지났다. 1번부터 다시 한다 |
| 403, `not_staff` | 담당자 계정이 아니다. 글에 `not_staff`가 보이면 `auth_required`가 함께 나와도 이 줄이다 |
| "볼 수 있는 집이 없습니다" | `AI_HOUSEHOLD_IDS`가 비었거나, 그 담당자가 맡은 집이 설정에 없다 |
| "설정에 없는 집은 넣지 않았습니다" | 시연용 담당자에게 설정에 없는 집이 배정되어 있다. 답은 맞다 |
| `unknown_household` | 답 첫머리의 "볼 수 있는 집"에 있는 이름을 넣는다 |
| "자료를 모두 읽지 못했습니다", `unavailable:…` | 8절의 표와 같다 |
| 405, `method_not_allowed` | Inspector가 연결할 때 GET을 한 번 해 본다. 정상이다 |
| 404 | 함수가 아직 배포되지 않았거나 주소가 틀렸다 |

끄려면 `AI_HOUSEHOLD_IDS`를 비운다. 브리핑과 채팅도 함께 AI를 쓰지 않게 된다.

없애려면 PR #105를 Revert해 병합하고 대시보드 Edge Functions에서 `mcp`를 지운다. 다른 함수의 배포가 `mcp` 때문에 막혀도 같다.
