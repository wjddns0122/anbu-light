# 백엔드 기능 목록

[역할 안내](../README.md)와 [PRD](../../../docs/PRD.md) 6.2절의 요구 사항을 구현 단위로 나눈 목록이다. 우아한테크코스 프리코스 방식을 따른다.

- 기능을 구현하기 전에 이 목록에 항목을 먼저 적는다.
- 항목 하나를 커밋 하나로 올리고, 끝난 항목은 같은 커밋에서 `[x]`로 바꾼다.
- 기한은 역할 안내의 표와 PRD 10장을 따른다. 이 문서에는 다시 적지 않는다.

기준: 2026-12-04

## 개발 환경

12.01 논의에 따라 백엔드는 오픈소스 Supabase를 로컬에서 먼저 돌려 개발한다. 클라우드 프로젝트 `anbu-light`와 실제 기기의 전송 주소는 바뀌지 않았다.

| 준비물 | 설치 |
|---|---|
| Docker | Docker Desktop을 켜 둔다. Intel Mac에서 설치할 수 없으면 아래 Colima |
| Supabase CLI | `brew install supabase/tap/supabase` (3.5.0에서 확인). Intel Mac에서 Homebrew를 쓸 수 없으면 아래 방법 |

명령은 저장소 루트에서 실행한다.

| 명령 | 하는 일 |
|---|---|
| `supabase start --workdir software/backend` | 켜기. 처음에는 이미지를 내려받느라 몇 분 걸린다 |
| `supabase status --workdir software/backend` | 주소와 키 확인. 키는 채팅·저장소에 올리지 않는다 |
| `supabase migration up --workdir software/backend` | 실행 중인 로컬 DB에 새 마이그레이션을 적용한다 |
| `supabase db reset --workdir software/backend` | 마이그레이션과 seed를 다시 적용한다. 로컬 데이터는 지워진다 |
| `supabase test db --workdir software/backend` | DB 시험(pgTAP). 시험 데이터는 끝나면 되돌린다 |
| `supabase db advisors --workdir software/backend` | 보안·성능 점검 |
| `supabase stop --workdir software/backend` | 끄기 |

PR을 올리면 GitHub Actions([`.github/workflows/backend.yml`](../../../.github/workflows/backend.yml))가 같은 CLI 버전으로 `supabase test db`를 돌린다. Docker가 없는 곳에서 작업해도 PR에서 시험 결과를 확인할 수 있다.

| 대상 | 주소 |
|---|---|
| API | `http://127.0.0.1:54321` |
| 수신 함수 | `http://127.0.0.1:54321/functions/v1/ingest` |
| 음성 바로 보내기 함수 (B13) | `http://127.0.0.1:54321/functions/v1/voice-push` |
| AI 브리핑·채팅 함수 | `http://127.0.0.1:54321/functions/v1/briefing`, `http://127.0.0.1:54321/functions/v1/chat` |
| AI 조회 도구 (MCP) | `http://127.0.0.1:54321/functions/v1/mcp` |
| Studio (웹 관리 화면) | `http://127.0.0.1:54323` |
| DB | `postgresql://postgres:postgres@127.0.0.1:54322/postgres` |

수신 확인은 기기 없이 한다. 4항목이 모두 `OK`면 통과다.

```bash
DEVICE_TOKEN=local-test-token python3 hardware/share_ai/send_sample.py http://127.0.0.1:54321/functions/v1/ingest
```

`local-test-token`은 로컬 시험용 값이다. `seed.sql`이 이 값의 해시를 시험 기기 `sample-000`으로 넣는다. 실제 기기 토큰은 이 방식으로 넣지 않는다.

`seed.sql`은 로컬 화면 확인용 지어낸 자료(가구 5개: 정상, 비상, 확인 중 끊김, 시험 모드 확인 중, 기기 없음)도 넣는다 (2026.12.17 결정). 로그인은 `guardian1@example.com`·`guardian2@example.com`·`staff1@example.com`으로 하고, 이메일 코드는 로컬 Mailpit(`http://127.0.0.1:54324`)에서 본다. 시각은 seed를 넣은 순간 기준이라 예약 작업이 돌면 상태가 바뀐다. 처음 모양이 필요하면 `supabase db reset`을 다시 한다.

### Homebrew·Docker Desktop을 쓸 수 없을 때 (Intel Mac)

Homebrew 공식 설치 스크립트는 Intel Mac에서 `Homebrew on macOS is only supported on Apple Silicon processors!`를 내고 멈춘다 (12.03 확인). 관리자 권한이 없으면 Docker Desktop도 설치할 수 없다. 이때는 각 배포처의 공식 파일을 받아 `~/.local`에 설치한다. 관리자 권한은 필요 없다. 받은 파일은 배포처가 함께 올린 체크섬으로 확인하고, 체크섬이 `OK`일 때만 설치한다. 아래 버전은 2026-12-03 macOS 13 Intel Mac에서 확인했다.

아래 블록을 같은 터미널에서 차례로 실행한다. 먼저 내려받을 임시 폴더로 옮긴다.

```bash
mkdir -p ~/.local/bin && cd "$(mktemp -d)"
```

Supabase CLI 3.5.0 (CI와 같은 버전)

```bash
curl -fsSLO https://github.com/supabase/cli/releases/download/v3.5.0/supabase_3.5.0_darwin_amd64.tar.gz
curl -fsSLO https://github.com/supabase/cli/releases/download/v3.5.0/checksums.txt
grep ' supabase_3.5.0_darwin_amd64.tar.gz$' checksums.txt | shasum -a 256 -c - && tar -xzf supabase_3.5.0_darwin_amd64.tar.gz supabase && install -m 755 supabase ~/.local/bin/
```

Lima 2.3.0 (Colima가 쓰는 가상 머신 도구)

```bash
curl -fsSLO https://github.com/lima-vm/lima/releases/download/v2.3.0/lima-2.3.0-Darwin-x86_64.tar.gz
curl -fsSLO https://github.com/lima-vm/lima/releases/download/v2.3.0/SHA256SUMS
grep ' lima-2.3.0-Darwin-x86_64.tar.gz$' SHA256SUMS | shasum -a 256 -c - && tar -xzf lima-2.3.0-Darwin-x86_64.tar.gz -C ~/.local
```

Colima 0.10.3 (Docker 엔진을 띄운다)

```bash
curl -fsSLO https://github.com/abiosoft/colima/releases/download/v0.10.3/colima-Darwin-x86_64
curl -fsSLO https://github.com/abiosoft/colima/releases/download/v0.10.3/colima-Darwin-x86_64.sha256sum
shasum -a 256 -c colima-Darwin-x86_64.sha256sum && install -m 755 colima-Darwin-x86_64 ~/.local/bin/colima
```

Docker CLI 29.10.1

```bash
curl -fsSLO https://download.docker.com/mac/static/stable/x86_64/docker-29.10.1.tgz
curl -fsSLO https://download.docker.com/mac/static/stable/x86_64/docker-29.10.1.tgz.sha256
shasum -a 256 -c docker-29.10.1.tgz.sha256 && tar -xzf docker-29.10.1.tgz docker/docker && install -m 755 docker/docker ~/.local/bin/
```

`~/.zshrc`에 `export PATH="$HOME/.local/bin:$PATH"`를 한 줄 넣고 터미널을 다시 연다. 그다음 처음 한 번 Docker 엔진을 만든다.

```bash
colima start --vm-type vz --mount-type virtiofs --cpus 4 --memory 8 --disk 60
```

- 재부팅 뒤에는 `colima start`만 실행한다. 처음 준 설정을 기억한다.
- 메모리 8GB를 가상 머신에 주므로, 다 쓰면 `supabase stop --workdir software/backend` 뒤에 `colima stop`으로 끈다.
- `--vm-type vz`는 macOS 13 이상에서 쓴다.
- Colima가 Docker 컨텍스트 `colima`를 만들고 기본으로 정한다. Supabase CLI는 이 컨텍스트를 그대로 쓴다.
- Supabase CLI 버전을 바꿀 때는 위 준비물 표, 이 절의 Supabase CLI 내려받기 명령, [`.github/workflows/backend.yml`](../../../.github/workflows/backend.yml)의 버전을 같은 PR에서 함께 바꾼다.

### 폴더

```
software/backend/
├── README.md               역할 안내 (요구 사항)
├── docs/README.md          이 문서 (기능 목록)
└── supabase/
    ├── config.jsonc        로컬 스택 설정. ingest는 JWT 검사를 끄고 기기 토큰으로 인증
    ├── functions/ingest/   수신 함수. ingest.ts가 처리, index.ts가 연결
    ├── functions/push/     보호자 푸시 함수 (B6). push.ts가 처리, index.ts가 연결
    ├── functions/weather/  기상청 특보 조회 함수 (B10). kma.ts가 응답 읽기, weather.ts가 처리, index.ts가 연결
    ├── functions/voice-push/ 음성 바로 보내기 기기용 함수 (B13). voice-push.ts가 처리, index.ts가 연결
    ├── functions/briefing/, functions/chat/ AI 브리핑·채팅 함수 (담당자용). handler.ts가 처리, index.ts가 연결
    ├── functions/mcp/      같은 조회 도구를 MCP로 여는 함수 (담당자용, 읽기 전용)
    ├── functions/_shared/  세 함수가 함께 쓰는 코드. briefing/은 문장·AI·조회, staff-*.ts는 로그인 확인과 입구. 따로 배포되지 않는다
    ├── functions/tests/    함수 단위 시험 (Deno)
    ├── migrations/         표 정의와 접근 제어
    ├── tests/database/     DB 시험 (pgTAP)
    ├── tests/demo/         AI 시연용 자료를 넣고 지우는 SQL. 사람이 SQL Editor에서 실행한다 (AI_시연_준비.md)
    └── seed.sql            로컬 시험 기기와 화면 확인용 지어낸 자료
```

`functions/ingest/index.ts`와 첫 마이그레이션은 `hardware/cloud/`에서 복사해 왔다. I2 응답(2026.12.17)부터는 `software/backend` 쪽만 고친다. `hardware/cloud/`의 사본은 옛 응답(`saved`·`duplicated`·`rejected`) 그대로이고, `main`에 병합되면 CI의 클라우드 반영(`backend.yml`의 함수 배포)으로 `software/backend`의 수신 함수가 배포 기준이 된다.

클라우드 데이터베이스는 손으로 바꾸지 않고, `main`에 병합된 마이그레이션만 CI가 반영한다 (12.16 결정). 준비와 이력 맞추기는 [클라우드 반영](클라우드_반영.md)에 있다.

## 기능 목록

### B0 기기 수신 `POST /ingest`

- [x] 기기 토큰(`X-Device-Token`)을 SHA-256 해시로 비교해 인증한다
- [x] 성공은 정확히 200을 준다
- [x] `(device_id, boot_id, seq)`가 같은 기록은 한 번만 저장하고, 다시 와도 200을 준다
- [x] 형식이 틀린 기록은 `rejected_records`에 따로 넣고 200을 준다
- [x] 모르는 `type`·`name`·필드도 원문(`data` 열)으로 저장한다
- [x] `test_mode` 표시가 없는 묶음은 시험 기록으로 본다
- [x] 묶음의 `dropped`(이번 부팅에서 기기가 버린 기록의 누적 수)를 새로 넣는 기록의 `records.dropped`에 저장한다. 기기별·부팅별 최신 값은 `max(dropped)`로 본다 (2026-12-21, 앱·대시보드에는 열지 않는다)
- [x] 로컬 Supabase에서 `send_sample.py` 4항목을 통과한다
- [x] 실제 기기의 클라우드 전송을 확인한다 (하드웨어 H2와 함께. 12.27 1호기 실제 모드, PR #91)
- [ ] 옛 `service_role` 키를 새 secret 키로 바꾼다

예외 상황 (지금 동작)

| 상황 | 응답 |
|---|---|
| POST가 아닌 요청 | 404 |
| 토큰 없음, 틀린 토큰, 없는 기기 | 401 |
| 본문 없음, 64KB 초과 | 413 |
| JSON 오류, `device_id`·`boot_id` 형식 오류, `records`가 배열이 아니거나 60개 초과 | 400 |
| DB 오류, 기록을 넣은 뒤 I2 응답 계산 실패 (기기가 다시 보내면 중복으로 빠진다) | 500 |

### B1 DB 스키마

- [x] `households`: 가구 별칭, 담당 기관
- [x] `members`, `household_members`: Supabase Auth 사용자, 역할(`guardian`·`staff`), 가구 배정
- [x] `devices`에 가구를 연결한다. 배정 전에도 기기 수신이 가능하다
- [x] `alerts`, `alert_actions`: 알림 상태와 처리 기록. 종료 상태에는 시각과 사유가 필요하며, 사유는 AI 라벨로 쓴다
- [x] `voice_messages`: 가족 음성 파일 경로와 번호 (번호는 2026.12.22부터 모든 가구가 함께 쓴다, B8)
- [x] `push_tokens`: 보호자 앱의 FCM 등록 토큰 (B6)

### B2 접근 제어 (RLS)

로그인한 앱 사용자(`authenticated` 역할)는 `household_members`로 연결된 가구의 데이터를 읽기만 한다. 보호자와 담당자 모두 같은 규칙을 따른다. 상태 변경은 B7 함수(RPC)로 연다.

- [x] 보호자는 자기 가구만 본다
- [x] 담당자는 배정된 가구만 본다 (여러 가구 배정 포함)
- [x] 가구에 연결되지 않은 사용자는 자기 `members` 행만 본다. `members` 행이 없는 Auth 사용자(로그인하면 트리거가 행을 만들므로, 운영자가 행을 지운 경우)와 로그인하지 않은 사용자(`anon`)는 아무것도 읽지 못한다
- [x] 앱 사용자는 표를 직접 추가·수정·삭제하지 못한다
- [x] 기기 토큰 해시(`token_hash`)와 원본 기록(`records`, `rejected_records`와 그 번호 시퀀스)은 앱에 열지 않는다
- [x] 다른 가구 데이터가 보이지 않는지 pgTAP으로 시험한다. 표별 권한, 시스템 처리 이력(`actor = 'system'`인 행), 수신 함수(`service_role`)의 쓰기도 함께 확인한다
- [x] 권한 시험이 B3 이후에 만들 표·뷰·시퀀스·함수의 형태를 확인한다. `public`의 뷰는 `security_invoker`와 읽는 관계, `public`의 구체화 뷰·외부 표는 `authenticated`의 읽기 권한, `private`의 표·뷰·시퀀스는 `anon`·`authenticated` 권한을 본다. `public` 함수는 실행 권한과 `security definer` 여부, `private` 함수는 PUBLIC 실행 권한, `public`·`private` 함수는 설정(`search_path`만 빈 값)을 보고, 그 밖의 schema에는 앱 객체가 없는지 본다. 규칙마다 위반 객체를 만들어 검사가 잡는지도 시험 안에서 확인한다

앱에서 `devices`를 읽을 때는 `select=device_id,household_id`처럼 열 이름을 적는다. `token_hash` 열을 막아 두었기 때문에 `select=*`는 거부된다.

정책은 `private.member_household_ids()` 하나로 사용자가 연결된 가구를 찾는다. 이 함수는 API에 노출되지 않는 `private` schema에 있다. 원본 기록은 앱에 열지 않는다. 화면에는 A1 집계 표 `hourly_activity`와 배정 이력 `device_assignments`(열 권한으로 `household_id`·`valid_from`·`valid_to`만)를 같은 정책 모양으로 보여 준다 ([A1 설계](../../ai/docs/A1_시간대별_집계_설계.md) 7절). 지금 상태의 마지막 움직임 시각과 마지막 수신 시각은 이 표가 아니라 B5의 `device_status`가 맡는다 (I3 제안 4절, A1 설계 12절 9번).

Supabase는 `public` schema에 새로 만든 표·뷰·시퀀스·함수를 `anon`·`authenticated`에 기본으로 연다. 새로 만들 때는 B0·B1처럼 권한을 먼저 회수하고, identity 열이 있으면 시퀀스 권한도 회수한다. B0에서 빠졌던 `rejected_records_id_seq`는 B2에서 닫았다. 표와 뷰는 `tests/database/b2_rls.test.sql`의 권한 시험 대상(`b2_tables`)에도 넣는다. 넣지 않으면 시험이 실패한다.

B3 이후에 만드는 표·뷰·시퀀스·함수는 아래 규칙을 지킨다. 권한 시험은 아래 규칙 가운데 옵션·권한·함수 설정·schema·뷰가 읽는 관계처럼 데이터베이스 정의에서 보이는 것만 확인한다. 다음은 리뷰와 각 기능의 동작 시험에서 확인한다.

- `public` 표의 정책이 `private.member_household_ids()`로 가구를 거르거나 `auth.uid()`로 자기 행만 여는지 (`using (true)` 금지). 새 표는 시험 4절에 가구별 읽기 시험도 더한다
- `private`의 `security definer` 함수가 호출자의 가구를 확인하는지
- 함수 본문이 이름을 schema까지 적었는지, 본문에서 `set_config('role', …)`처럼 역할을 바꾸지 않는지
- `public`의 invoker 함수 본문과 뷰가 `public` 밖의 관계와 그것을 읽는 함수(`realtime`, `supabase_functions`, `extensions.pg_stat_statements()`, `pg_class`·`pg_stat_activity` 같은 시스템 카탈로그 등)를 읽지 않는지. `auth.uid()`, `private` 함수, `now()`·`count()`·`coalesce()` 같은 내장 함수와 연산자는 괜찮다. 시험은 뷰가 읽는 관계(관계 의존)만 본다. 뷰 안의 함수 호출은 함수 의존으로 남고, 함수 본문은 검사 대상이 아니며, `pg_class` 같은 고정 시스템 카탈로그 참조는 의존 기록이 남지 않는다

| 대상 | 규칙 | 이유 |
|---|---|---|
| `public`의 표 | RLS를 켜고 권한을 회수한다. 앱에 보여 줄 표만 `authenticated`에 `select`를 열고, 정책은 `for select to authenticated`로 만든다. 표는 시험의 `b2_tables`에 넣는다 | Supabase가 새 표를 `anon`·`authenticated`에 모든 권한으로 연다. 앱의 쓰기는 `b2_rpc`에 넣은 함수(RPC)로만 한다 |
| `public`의 뷰 | `create view … with (security_invoker = on)`으로 만들고 `public`의 표·뷰만 읽는다 | 이 옵션이 없거나 꺼져 있으면 뷰 소유자(`postgres`) 권한으로 실행되어 RLS를 건너뛴다. `public` 밖에는 RLS 없이 `anon`·`authenticated`가 읽을 수 있는 관계(`realtime.subscription` 등)가 있다 |
| `public`의 구체화 뷰, 외부 표 | `authenticated`에 열지 않는다 | RLS를 켤 수 없다. 화면에 필요하면 원래 표를 읽는 `security_invoker` 뷰나 함수로 보여 준다. 닫은 구체화 뷰를 뷰로 감싸면 권한 오류가 난다 |
| `private`의 표·뷰·시퀀스 | 되도록 두지 않고, 두더라도 `anon`·`authenticated`에 아무 권한도 주지 않는다. 읽기는 `private`의 `security definer` 함수만 한다 | `public`의 `security_invoker` 뷰나 함수로 감싸면 RLS를 건너뛴다. 권한 오류의 HINT가 `GRANT SELECT … TO authenticated`를 권해도 따르지 않는다 |
| `public` 함수 | `security invoker`(기본값)로 만들고, 본문은 `public`의 표·뷰만 읽는다 (`private` 함수 호출은 괜찮다). `revoke all on function … from public, anon, authenticated` 뒤, 앱에 열 함수만 `authenticated`에 `grant execute`하고 시험의 `b2_rpc`에 넣는다. 서버(수신 함수 등)만 부르는 함수는 `service_role`에만 `grant execute`하고 `b2_service_rpc`에 넣는다 | Supabase가 새 함수를 `anon`·`authenticated`에 기본으로 열어 `/rest/v1/rpc/`로 부를 수 있다. `public`은 API로 노출되므로 RLS를 건너뛰는 `security definer` 함수를 두지 않는다. 본문 제한은 `public`의 뷰와 같은 이유다 |
| 높은 권한이 필요한 처리 | `private`에 `security definer` 함수로 만들고, 안에서 `private.member_household_ids()`로 호출자의 가구인지 확인한다. `revoke all on function … from public` 뒤 `authenticated`에만 `grant execute`하고, 앱은 `public`의 invoker 함수를 거쳐 부른다 | RLS를 건너뛰는 코드를 API 밖에 두고 호출자 확인을 함수 안에서 한다. PostgreSQL은 새 함수를 PUBLIC에 기본으로 연다 |
| 운영자 함수 (B9 기기 추가·이동 등) | `private`에 `security invoker` 함수로 만들고 `revoke all on function … from public` 뒤 `service_role`에만 `grant execute`한다. 운영자는 SQL Editor(`postgres`)에서 부른다 | API에 노출되지 않고 앱 사용자는 부를 수 없다. 부르는 역할의 표 권한으로 돌므로 `security definer`가 필요 없다 |
| `public`·`private`의 모든 함수와 프로시저 | `set search_path = ''`만 붙이고 이름은 schema까지 적는다. `set role` 같은 다른 설정은 붙이지 않는다 (집계 함수는 제외) | 호출자가 바꾼 `search_path`로 다른 객체를 실행시키지 못하게 하고, 설정으로 역할을 바꿔 권한을 넘지 못하게 한다. 설정을 붙인 프로시저는 `COMMIT`·`ROLLBACK`을 쓸 수 없으므로(함수도 쓸 수 없다), 중간 `COMMIT` 없이 한 번의 호출 안에서 끝나게 만든다 |
| `public`·`private` 밖 (`extensions`, 새 schema 등) | 표·뷰·시퀀스·함수를 만들지 않는다. 확장은 `create extension … with schema extensions`로 설치하고, `extensions`에는 확장만 둔다. 새 schema가 필요하면 권한 시험을 먼저 넓힌다. 예외: `pg_cron`은 확장 정의가 schema를 `pg_catalog`로 고정하므로(`relocatable = false`) `with schema pg_catalog`로 설치한다. 확장이 만드는 `cron` schema에 `anon`·`authenticated`의 USAGE가 없는지 시험 1절에서 확인한다 (A1) | `extensions` 등은 `anon`·`authenticated`에 USAGE가 열려 있고 새 함수는 PUBLIC에 열리므로, `public`의 invoker 뷰·함수로 감싸면 RLS를 건너뛴다. schema를 적지 않은 확장은 `public`에 들어가 확장 함수가 API에 열리고 권한 시험이 실패한다 |

Realtime과 Storage의 권한은 이 시험이 다루지 않는다. 쓰게 되면 그 기능의 PR에서 권한 시험을 넓힌다.

- Realtime: `public` 표를 `supabase_realtime` publication에 넣지 않는다. Postgres Changes는 RLS가 켜진 표라도 `DELETE` 이벤트를 모든 구독자에게 보내고 기본 키를 담는다. 지금 계획은 대시보드 1분 자동 갱신(PRD F6)과 푸시 알림이다
- Storage(B8): 버킷은 비공개로 두고, `storage.objects` 정책은 경로의 가구 ID를 `private.member_household_ids()`로 거른다. `bucket_id`만 거르는 정책은 쓰지 않는다. 정책 모양과 동작은 `tests/database/b8_voice.test.sql`이 확인한다

### B3 알림 생성과 I2 응답

기기 기록 가운데 알림이 필요한 사건으로 알림(`alerts`)을 만든다. 수신 함수가 `records`에 넣는 문장 안에서 DB 트리거(`records_create_alert`, 함수 `private.create_alert_from_record`)가 처리한다. 사건별 처리와 I2 응답 제안은 [I2_응답_제안.md](I2_응답_제안.md)에 있다.

- [x] `emergency`로 비상 알림을 만든다. 처음부터 기관 단계(`agency`)로 만들어 B4의 단계 올림을 거치지 않는다 (PRD S3의 동시 알림은 보호자 푸시 B6, 기관 대시보드의 위험 표시 B7). 기기가 아직 비상 상태일 때 다시 온 비상은 그 알림에 처리 기록만 남기고, 보호자가 닫은 뒤 다시 누르면 새 알림을 만든다. 확인만 하고 닫지 않은 비상은 마지막 사람 처리에서 10분이 지나면 합치지 않고 새 알림을 만든다 (2026-12-29, [B6 문서](B6_푸시.md) 2.4절)
- [x] `check_no_response`로 보호자 단계 무응답 알림을 만든다
- [x] `temp_high`·`temp_low`로 보호자 단계 온도 알림을 만든다. `temp_normal`이 오면 아무도 처리하지 않은 온도 알림을 종료(사유 `normal`)로 닫고, 사람이 처리 중인 알림에는 처리 기록만 남긴다
- [x] `check_ok_late`가 오면 바로 앞 무응답 알림에 처리 기록만 남긴다. 둘 사이에 기기 상태를 바꾸는 기록이 있으면 짝이 아니다. 종료 사유는 보호자가 정한다
- [x] 늦게 도착한 비상도 알림을 만든다. 발생 시각(`occurred_at`, 기기의 `t_ms`)과 받은 시각(`created_at`)을 함께 저장한다
- [x] `test_mode` 기기의 알림에는 시험 표시를 붙인다
- [x] 다시 보낸 기록으로 알림이 두 번 생기지 않는다. 알림에 만든 기록의 열쇠(`device_id`, `boot_id`, `seq`)를 남긴다
- [x] 알림의 가구는 기록이 생긴 시각(발생 시각, 없으면 받은 시각)에 기기가 배정돼 있던 가구다 (`device_assignments`, I3 5절 "알림의 가구"). 그 시각에 배정이 없으면 알림을 만들지 않는다
- [x] 새 비상 알림에 시스템 `notified_agency` 기록을, `temp_normal`로 자동으로 닫은 알림에 시스템 `closed` 기록을 남긴다 (I3 5절)
- [x] `alerts`에 `alert_no`(짧은 번호, 전체 순번. 번호 방식은 I3 10절 22번에서 정한다), `last_motion_at`(알림을 만들 때 그 배정 구간의 마지막 움직임), `check_started_at`(무응답 알림의 확인 시작 시각)을 채운다
- [x] I2 응답: 수신 함수 응답에 `alerts`·`commands`·`voice`(B8, 기기가 `voice_version`을 보낼 때만)를 넣는다. 제안서 8절은 2026.12.17에 제안대로 정했다 (기한까지 하드웨어 응답 없음, 구승민 결정). 응답은 DB 함수 `public.ingest_response`(service_role 전용, 권한 시험의 `b2_service_rpc`)가 기록을 넣은 뒤의 DB 상태로 계산한다
- [x] 하드웨어 문서(`openapi.yaml`, `share_ai/README.md`)와 PRD 8장 반영 (PR #38, 12.21 병합)

알림을 읽는 범위는 단계와 상관없이 그 가구의 보호자·담당자 전체다 (B2). 단계(`stage`)는 대시보드에서 위험으로 보일지(B7)를 정하는 데 쓴다. 보호자 푸시(B6)는 단계와 상관없이 새 알림마다 보낸다. 트리거가 남기는 처리 기록(`alert_actions.type`)은 `notified_agency`, `emergency_repeated`, `temp_normal`, `closed`, `check_ok_late`이고 모두 시스템 기록(`actor = 'system'`, `member_id` 없음)이다. 이름은 I3 5절의 표를 따른다.

기록의 발생 시각은 `private.record_event_at`이 정한다. `t_ms`가 [받은 시각 − 72시간, 받은 시각 + 5분] 안일 때만 쓰고 (A1 설계 4.2절), 알림의 가구와 확인 시작 시각은 발생 시각이 없으면 받은 시각으로 정한다. `alerts.occurred_at`은 지금처럼 `t_ms`가 시각 범위 안이면 그대로 넣는다. 기기의 마지막 움직임·온습도 기록은 `private.latest_device_record`가 `records (device_id, received_at)` 색인으로 찾는다. B5 기기 상태도 같은 함수를 쓴다.

시험은 `tests/database/b3_alerts.test.sql`이다. 비상 합치기, `temp_normal`, `check_ok_late`의 조건(기기·부팅·가구·상태·기록 순서)과 `t_ms` 범위는 하나만 빠져도 시험이 실패하도록 미끼를 둔다.

I2 응답 시험은 `tests/database/i2_response.test.sql`(비상 합치기, 닫힌 알림 뒤 다시 누름, 확인한 지 10분이 지난 뒤 다시 누름, 다른 부팅, 등록되지 않은 기기, 보호자가 없는 가구, 같은 묶음 다시 보냄, 온도 알림)과 `functions/tests/ingest-test.ts`(수신 함수가 응답을 I2 모양으로 전하는지)다. 함수 시험은 Deno 2로 돈다 (Docker 없이): `deno test software/backend/supabase/functions/tests/ingest-test.ts`. CI는 `backend.yml`의 함수 시험이다.

알고 있는 한계:

- 비상 합치기와 `check_ok_late` 짝 찾기는 기기가 한 부팅의 기록을 `seq` 순서로 보낸다는 것(펌웨어 보장)에 기댄다.
- 기기는 부팅하면 온도 상태를 정상에서 다시 시작한다. `fw 0.5.0`부터는 부팅 뒤 첫 판정이 정상이면 `temp_normal`을 보내, 이전 부팅에서 생기고 아무도 처리하지 않은 온도 알림이 닫힌다 (PR #70). 부팅 뒤에도 위험 온도면 온도 알림이 하나 더 생긴다.
- 기기 큐가 넘치면 오래된 기록부터 버려진다. `fw 0.7.0`부터 사건 기록(200개)은 움직임·버튼·온습도(1,800개)와 큐가 따로라 센서 기록에 밀려나지 않는다 (PR #74). 사건 큐까지 넘쳐 버려진 비상·무응답 기록으로는 알림이 생기지 않는다. 묶음의 `dropped`는 `records.dropped`에 저장한다 (B0). 기기 상태(B5·B7)에는 보이지 않는다.
- 가구에 등록되지 않은 기기(B9 전)의 사건과, 배정 전에 생긴 기록으로는 알림을 만들지 않는다. 기기를 다른 가구로 옮길 때는 이전 가구의 열린 알림을 사람이 처리한 뒤 옮긴다 (2026.12.17 결정, I3 10절 21번). 이동 함수 `private.move_device`(B9)는 이전 가구에 그 기기의 열린 알림이 있으면 거절한다.

### B4·B5·B10 예약 작업

예약 작업은 Supabase Cron(`pg_cron`)으로 만든다. 확장과 실행 기록 정리 작업(`cron-delete-run-details`, 7일 보관)은 A1 마이그레이션(`20261205061200_a1_hourly_activity.sql`)이 만들었으므로 같은 것을 쓴다. 명령에는 키·토큰을 넣지 않는다 (실행 기록에 남는다, [A1 설계](../../ai/docs/A1_시간대별_집계_설계.md) 8절).

| 작업 | 주기 | 함수 |
|---|---|---|
| `b4-escalate-no-response` | 1분 | `private.escalate_no_response_alerts()` |
| `b5-refresh-device-status` | 1분 | `private.refresh_device_status()` |
| `b6-retry-alert-pushes` | 1분 | `private.retry_alert_pushes()` (못 간 푸시가 있을 때만 Edge Function `push`를 부른다, B6) |
| `b10-escalate-temperature` | 1분 | `private.escalate_temperature_alerts()` |
| `b10-fetch-weather-warnings` | 10분 | `private.request_weather_fetch()` (Edge Function `weather`를 부른다) |

- [x] B4: 보호자 단계 무응답 알림을 30분 동안 아무도 확인하지 않으면 기관 단계로 올리고 시스템 `notified_agency`를 남긴다 (PRD S2-1). 보호자든 담당자든 확인(`acknowledged`)하면 멈춘다 (2026.12.17 결정, I3 10절 17번). 온도는 B4가 올리지 않고, 특보 중일 때만 B10이 올린다 (I3 10절 13번, [B10 문서](B10_특보.md)). 시험 모드 알림도 같은 경로다
- [x] B5: 기기마다 지금 상태를 `device_status`에 계산한다 (I3 4절). 마지막 수신, 마지막 움직임, 온습도, 센서 오류(`sensor_error_at`, 2026.12.17 결정), 확인 중, 펌웨어, 시험 모드, 지금 배정 가구(`household_id`, 읽기 정책), A1 작업의 마지막 성공 시각(`activity_at`, `cron.job_run_details`에서 옮겨 적는다)
- [x] B5: 끊긴 지 10분부터 끊긴 구간을 `device_offline_spans`에 기록한다 (2026.12.17 결정, I3 10절 24번). 대시보드 D7 연결 띠가 읽는다
- [x] B5: 끊긴 지 1시간이면 보호자 단계, 6시간이면 기관 단계 `offline` 알림 (PRD D5). 확인 도중 끊겨도 이 규칙만 따른다 (I3 5절). `occurred_at`은 끊기기 전 마지막 수신이고, 확인 중에 끊겼으면 그 확인의 시작 시각을 `check_started_at`에 남긴다 (확인 중 끊김, 2026.12.17 결정)
- [x] B5: 다시 연결되면 `reconnected` 기록을 남기고, 보호자 단계의 `open` 알림만 사유 `device_issue`로 닫고 시스템 `closed`를 남긴다. 기관 단계까지 간 알림과 사람이 처리 중인 알림은 사람이 닫는다 (2026.12.17 결정)
- [x] B5: 외출·부재 중(`household_settings.away_until`이 지금보다 뒤)인 가구는 1시간 `offline` 알림을 만들지 않고 6시간 단계 올림도 하지 않는다. 끊긴 구간과 상태 표시는 그대로다 (B14, 2026-12-25)

B5와 A1의 예약 작업이 실패하면 화면은 "서버 갱신 지연"만 보인다 (`household_status.status_at`, I3 3절). B4와 B10의 실패는 화면에 보이지 않는다. 원인은 운영자가 `cron.job_run_details`에서 보고 ([A1 설계](../../ai/docs/A1_시간대별_집계_설계.md) 8.2절), 특보 조회의 실패는 `weather_fetch_status`에서 본다 ([B10 문서](B10_특보.md) 5절). 작업은 따로 돌아서 하나가 실패해도 다른 작업은 멈추지 않는다.

시험은 `tests/database/b5_device_status.test.sql`(I3 4절 끊김 기록의 시험 기준 1~5 포함)과 `b4_escalation.test.sql`이다. 시각은 `now()` 기준으로 기록의 받은 시각을 앞으로 당겨 만든다.

알고 있는 한계:

- 마지막 움직임·온습도는 조건에 맞는 기록 가운데 가장 늦게 받은 기록부터 72시간 5분 안에 받은 기록만 본다. 발생 시각 범위(받은 시각 − 72시간 ~ + 5분) 밖의 기록은 쓰지 않으므로 결과는 같다.
- 끊긴 채 기기를 옮기면 새 가구의 끊김은 배정 시작부터 센다. 그래서 새 가구의 `offline` 알림은 배정 1시간 뒤에 따로 생긴다. 옮기기 전에 이전 가구의 열린 알림은 사람이 처리한다 (I3 10절 21번).

### B6 푸시

Firebase는 푸시(FCM) 전용으로 쓴다 (PRD D11, 2026-12-16 다시 정함). 설계, 클라우드 설정, 확인 방법은 [B6_푸시.md](B6_푸시.md)에 있다. 앱 쪽 약속은 [I3 제안](I3_조회_제안.md) 9절에 있다.

- [x] 푸시 방식을 정한다: FCM HTTP v1, Edge Function `push`
- [x] 앱이 자기 토큰을 등록·해제하는 함수 `register_push_token`, `unregister_push_token`을 만든다. 표 `push_tokens`는 앱에 열지 않는다
- [x] 새 알림마다 트리거(`alerts_request_push`)가 pg_net으로 함수를 부른다. 주소와 호출 비밀값은 Vault에서 읽고, 없으면 부르지 않는다. 실패해도 알림 생성은 실패하지 않는다
- [x] 그 가구의 보호자 토큰마다 보내고, 무효 토큰을 지우고, 보냈으면 `notified_guardian` 처리 기록을 남긴다
- [x] 시험 모드 알림은 `[시험]`을 붙여 보낸다 (2026-12-17 확정. 바꿀 때는 `push.ts`의 `SEND_TEST_MODE_ALERTS` 하나만 바꾼다)
- [x] 방문 결과 푸시 (2026-12-22): "보호자에게 알림"을 켠 방문 결과가 저장되면 트리거(`visit_results_request_push`)가 같은 함수를 부른다. 보낸 기록 `visit_result_pushes`로 한 결과에 한 번만 보내고, 한 명에게도 못 보냈으면 다시 저장할 때 다시 시도한다 (지금 대시보드 화면에서는 다시 저장할 수 없다. B6 문서 7절). 메시지는 `data.type`(`alert`·`visit_result`)으로 가른다 (B6 문서 2.1절)
- [x] 못 간 알림 푸시 다시 보내기 (2026-12-28): 1분 예약 작업(`b6-retry-alert-pushes`)이 못 간 휴대폰에만 다시 보낸다. 간격은 1·2·4·8분, 최대 10분이고 1시간이 지나거나 누가 확인하면 그만둔다. 보낼 것이 없으면 함수를 부르지 않는다. 보낸 기록은 `alert_push_deliveries`, 다음 시각은 `alert_pushes`에 두고 앱에 열지 않는다 (B6 문서 2.2절. 시험 `b6_push_retry.test.sql`, `push-test.ts`)
- [x] 비상 버튼을 다시 누르면 다시 알리기 (2026-12-29): 아무도 확인하지 않은(`open`) 비상에 `emergency_repeated`가 남으면 트리거(`alert_actions_request_repeated_push`)가 보호자 휴대폰 모두에 다시 보낸다. 최소 간격은 1분이고, 확인·방문 요청된 지 10분이 안 된 알림은 처리 기록만 남긴다. 메시지 모양은 그대로다 (B6 문서 2.3절. 시험 `b6_push_repeat.test.sql`, `push-test.ts`)
- [ ] 클라우드 설정 (Firebase 프로젝트, 함수 비밀값, Vault)과 실제 폰 도착 확인 (통합 테스트 1)

트리거 함수 `private.request_alert_push`, `private.request_visit_result_push`, `private.request_repeated_emergency_push`는 Vault를 읽으려고 `security definer`로 실행한다. 트리거라 호출자의 가구를 확인하지 않는다 (B2 규칙의 예외). 앱 사용자는 실행할 수 없다.

함수 단위 시험은 Deno 2로 돈다 (Docker 없이): `deno test software/backend/supabase/functions/tests/push-test.ts`. CI는 `backend.yml`의 함수 시험이다.

### B7 대시보드 조회 (I3)

뷰와 함수는 B2 절의 권한 규칙을 따른다. 앱·대시보드가 읽는 표·뷰·함수의 제안은 [I3_조회_제안.md](I3_조회_제안.md)에 있다.

- [x] I3 제안을 확정한다 (PR #28, 2026-12-17 병합. 승인 요건은 12.16 회의 합의로 갈음). 12.17 보완은 PR #36이다
- [x] 가구 상태 뷰 `household_status`를 만든다 (I3 3절, `security_invoker`). 상태 규칙 `emergency` > `alert` > `offline` > `checking` > `normal`과 `status_rank`, 대표 알림, `agency_alert_count`, 담당자 수 `staff_count`(I3 10절 19번), 기기 열(`device_status`, `sensor_error_at` 포함)을 준다. 시험은 `tests/database/b7_household_status.test.sql`
- [x] 기관 단계(`agency`) 알림은 만들어지는 즉시 대시보드에 위험으로 보인다 (`household_status.agency_alert_count`. 비상은 처음부터 기관 단계, 무응답은 B4, 끊김은 B5, 특보 중 온도는 B10)
- [x] 로그인 뒤 `members` 행: `auth.users` 트리거(`on_auth_user_created_create_member`)가 보호자 행을 만든다 (I3 6절)
- [x] `members.display_name`과 `update_my_profile` (30자 이내, 빈 값이면 지움)
- [x] `member_phones`와 `update_my_phone`: 보호자 본인과 그 가구에 배정된 담당자만 읽는다 (I3 10절 1번의 (가)(나)(다))
- [x] `alert_actions.actor`(`member`·`system`)와 `type`·`actor` 제약 (I3 5절). actor를 적지 않은 기록은 `system`이다
- [x] `ack_alert`: 사람마다 확인 기록 하나, `state`는 `open`일 때만 바꾼다. 누가 확인하든 B4의 30분 올림이 멈춘다 (12.17 결정)
- [x] `close_alert(reason)`: 먼저 닫은 사람 기준, 사유에 `outing` 포함. 기관 단계 `offline` 알림도 사람이 닫는다 (12.17 결정)
- [x] `close_alert`가 비상·무응답 종료를 기기에 전한다 (I2 `alert_closed` 명령). 서버 쪽은 PR #37(I2 응답의 `commands`)로 구현했다. 기기가 명령을 받아 알림 상태를 푸는 처리는 `fw 0.5.0`에 들어갔다 (H4, PR #70)
- [x] `request_visit`, `submit_visit_result`, `visit_results` (I3 5·6절, 12.23). 시험은 `tests/database/b7_visit_results.test.sql`
  - `visit_results`는 알림마다 한 행이고, 그 가구의 보호자와 배정된 담당자가 읽는다 (I3 10절 2번)
  - `request_visit`: `open`·`acknowledged`이면 `visit_requested`로 바꾸고, 보호자 단계이면 기관 단계로 올리며 시스템 `notified_agency`를 남긴다. 이미 방문 요청한 알림은 그대로 돌려주고, 닫힌 알림은 `alert_already_closed`다
  - `submit_visit_result`: 담당자만 부른다 (`not_staff`). 열린 알림은 그 사유로 닫고, 닫힌 알림은 `close_reason`을 바꾸지 않는다. 다시 넣으면 결과를 마지막 입력으로 바꾼다
  - `notify_guardian`이 참이면 보호자에게 "방문 결과" 푸시를 보낸다 (2026-12-22). `visit_results`의 트리거 `visit_results_request_push`가 B6 발송 함수를 부르고, 한 결과에 한 번만 보낸다. 흐름은 [B6 문서](B6_푸시.md) 2.1절, 메시지 모양은 I3 9절에 있다. 시험은 `tests/database/b6_push.test.sql` 4번과 `functions/tests/push-test.ts`

시험은 `tests/database/i3_member_alert_rpc.test.sql`이다. 함수는 B2 규칙대로 `public`의 invoker 함수가 `private`의 definer 함수를 부르고, definer 함수가 `private.member_household_ids()`로 호출자의 가구를 확인한다. 트리거 함수 `private.create_member_for_user`는 호출자 확인이 없는 B2 규칙의 예외다 (앱이 부를 수 없다). 시험 자료는 트리거가 만든 `members` 행의 역할만 바꾼다 (`on conflict do update`).
- [ ] 프론트에 `software/frontend/mock/data.json`을 I3 이름(표·뷰·열)으로 바꾸도록 요청한다 (I3 제안 11절)

### B8·B9 음성과 기기 등록

- [x] B8: 가족 음성을 저장하고, 기기가 내려받을 만료 있는 주소를 준다 (I3 제안 8절, I2 제안 5절)
  - `voice_messages`에 `recorded_by`(올린 보호자)와 `duration_ms`(1~20000)를 더했다. B8 전에 넣은 행은 둘 다 비어 있을 수 있다
  - 비공개 Storage 버킷 `voice`: 크기 640 KiB(16 kHz 모노 16비트 20초 = 640,044바이트) 이하, `audio/wav`·`audio/x-wav`만 받는다. 경로는 `<household_id>/<uuid>.wav`이다
  - `storage.objects` 정책은 경로 앞의 가구 ID(`storage.foldername(name)[1]`)를 `private.member_household_ids()`로 거른다. 올리기(INSERT)는 그 가구의 보호자, 읽기(SELECT, 재생용 `createSignedUrl` 포함)는 그 가구의 보호자·담당자다. 덮어쓰기(UPDATE·`upsert`)와 지우기는 열지 않는다
  - `add_voice_message(p_household_id, p_storage_path, p_duration_ms)`: 그 가구의 보호자만 부른다 (담당자·다른 가구 보호자는 `not_guardian`). 경로 모양과 버킷의 파일을 확인하고(`invalid_path`), 길이를 확인한 뒤(`invalid_input`) 모든 가구가 함께 쓰는 번호(시퀀스 `private.voice_version_seq`)의 다음 값으로 행을 만든다. 같은 경로로 다시 부르면 새 번호 없이 그 행을 돌려준다 (앱의 재시도)
  - 기기 내려받기: 기기가 묶음에 `voice_version`을 보내고 그 번호가 가구의 지금 음성 번호(가장 큰 번호, 없으면 0)와 다르면 응답의 `voice`에 `{ version, url }`을 준다. 주소는 1시간 유효한 서명 주소다. 펌웨어는 `fw 0.6.0`부터 `voice_version`을 보낸다 (H9, PR #72). 보내지 않는 옛 펌웨어에는 `null`이다. `ingest_response`에 `p_voice_version`(기본값 null)을 더했다
  - 음성 번호 규칙 (2026.12.22 구승민 결정, ETag 방식. `20261222024829_voice_version_etag.sql`): 전체 규칙과 경우별 응답 표는 `I2_응답_제안.md` 5절이다
    - 번호는 가구마다 세지 않고 모든 가구가 함께 쓴다 (1부터 2³¹-1까지, 0은 "펌웨어 내장 음성만"). 한 가구 안에서 1, 2, 3으로 이어지지 않을 수 있다. 고유 조건도 가구별에서 전체로 바꿨다
    - 서버는 기기 번호가 가구의 지금 음성 번호와 같은지만 본다. 같으면 `null`, 다르면 지금 음성을 준다 (기기 번호가 더 커도 준다)
    - 다른데 가구에 음성이 없으면 `{ "version": 0, "url": null }`을 준다. 내장 음성으로 돌아가라는 뜻이고, 이때는 서명 주소를 만들지 않는다
    - 바꾼 까닭: 앞의 규칙(가구마다 1부터, 더 큰 번호만)으로는 기기를 다른 가구로 옮기면(B9) 새 가구의 음성을 받지 못하거나 앞 가구의 음성이 기기에 남았다
    - 이미 있는 행은 가구끼리 번호가 겹칠 때만 마이그레이션이 새로 매긴다. `add_voice_message`의 인자·이름·오류는 그대로다 (돌려주는 `version`의 뜻만 바뀐다)
  - 시험은 `tests/database/b8_voice.test.sql`(버킷·정책·`add_voice_message`·번호), `i2_response.test.sql` 6절(기기 응답, 옮긴 기기), `functions/tests/ingest-test.ts`(서명 주소, `url: null`)다
- [ ] B8 후속: 요청(I1) `openapi.yaml`에 `voice_version`을 더하는 하드웨어 문서 PR(#58), `device_status.voice_version`(기기 반영 여부, I3 8절)
- [x] B9: QR의 기기 ID로 기기를 가구에 등록한다. `register_device`가 등록 코드(해시만 저장, 한 번 쓰면 무효)를 확인하고 가구를 만들고, 보호자와 기기를 연결한다. 기기 추가(`private.add_device`)가 기기 토큰과 등록 코드를 함께 만든다 (2026.12.21 운영자 결정)
- [x] B9: 기기 이동 함수(`private.move_device`). 이전 가구에 그 기기의 열린 알림이 있으면 거절하고, 운영 절차서에 순서를 적는다 (I3 제안 10절 21번)

절차는 [B9 기기 등록 운영](B9_기기_등록_운영.md)에 있다 (기기 추가, 담당자 배정, 기기 이동, 잘못 등록). 시험은 `tests/database/b9_register_device.test.sql`이다. 운영자 함수는 `private`의 invoker 함수로 두고 `service_role`과 소유자 `postgres`만 실행한다 (앱에는 열지 않는다).

### B13 음성 바로 보내기 (2026-12-24, 팀장 승인)

보호자가 보낸 음성을 기기가 받자마자 한 번 튼다. 확인 질문용 가족 음성(B8)과는 별개다. 설계·응답 표·확인 방법은 [B13 음성 바로 보내기](B13_음성_바로_보내기.md)에 있다. 기기 → 서버 약속 I1(`openapi.yaml`)에 `/voice-push`를 더한다.

- [x] 표 `voice_pushes`와 읽기 정책 (같은 가구의 구성원). 넣기·바꾸기는 함수로만 한다
- [x] 비공개 Storage 버킷 `voice-push` (960 KiB, WAV). 그 가구의 보호자만 `<household_id>/<uuid>.wav`에 올리고 읽는다
- [x] `send_voice_push(p_household_id, p_storage_path, p_duration_ms, p_play_after)`: 보호자 확인(`not_member`), 경로·파일·길이·틀 시각 확인(`invalid_input`), 같은 경로 재시도는 같은 `id`
- [x] Edge Function `voice-push`: 기기 토큰 인증(ingest와 같다), `GET` 롱 폴링(1초 간격, `wait` 1~25초, 200 또는 204), `POST` 재생 결과(`played`·`heard`·`failed`). DB 함수 `claim_voice_push`·`ack_voice_push`(service_role 전용, `b2_service_rpc`)
- [x] 시험: `tests/database/voice_push.test.sql`, `functions/tests/voice-push-test.ts`
- [ ] 후속: I3 6절 표에 `send_voice_push` 더하기 (프론트 합의), 7일 지난 파일 정리, 실제 기기·앱으로 지연 확인

### B14 생활 시간 설정 (2026-12-25, 팀장 승인)

가구마다 주무시는 시간, 확인 시작 시간, 외출·부재를 정한다. 보호자 앱(F14)과 대시보드(F15)에서 바꾸고 기기(H14)는 I2 응답의 `settings`로 받는다. 설계·함수·응답은 [B14 생활 시간 설정](B14_생활_시간_설정.md)에 있다. 기기 응답 약속(I2)에 칸이 하나 는다 (팀장 승인, [I2 응답 제안](I2_응답_제안.md) 9절).

- [x] 표 `household_settings`(가구당 한 행, 없으면 기본값 22:00~07:00·480분·부재 없음)와 제약(10분 단위, 밤 3~14시간, 240·360·480·720, 부재 30일 안), 바뀐 기록 `household_settings_changes`, 읽기 정책 (그 가구의 보호자·담당자)
- [x] 기본값을 채운 실제 값: `private.household_settings_of`와 뷰 `household_settings_effective` (지난 부재는 `null`)
- [x] `update_household_settings(p_household_id, p_night_from, p_night_to, p_idle_limit_min, p_away_until)`: 그 가구의 보호자와 배정된 담당자(`not_member`), 값 검사(`invalid_input`), 바뀌었을 때만 저장하고 기록, 저장 뒤 실제 값을 jsonb로 돌려준다
- [x] I2 응답: `ingest_response`가 모든 응답에 `settings`(`night_from_min`·`night_to_min`·`idle_limit_min`·`away_until`)를 넣고 수신 함수가 전한다
- [x] B5: 부재 중 연결 끊김 알림 멈춤 (위 B4·B5 절)
- [x] 시험: `tests/database/b14_household_settings.test.sql`, `i2_response.test.sql`(응답 전체에 기본 settings), `functions/tests/ingest-test.ts`
- [ ] 후속: I3 6절 표에 함수·뷰 더하기 (프론트 합의), 앱·대시보드·펌웨어 적용 확인

### AI 브리핑·채팅 (PRD 번호 없음, 2026-12-28 구승민 결정으로 진행)

기관 담당자에게 먼저 볼 집과 까닭을 요약하고, 정해진 질문 다섯 가지에 답한다. 동작, 설정값, 검사 규칙과 한계, 평가 방법은 [AI 브리핑·채팅](AI_브리핑_채팅.md)에 있다.

- [x] 1단계: 사실 문장, 이름 가리기, Gemini 연결, 요약 검사, 질문 고르기와 답, 시험과 평가 명령 (`functions/_shared/briefing/`)
- [x] 2단계: 담당자 권한으로 조회하는 `briefing`·`chat` 함수 (`functions/briefing/`, `functions/chat/`, 조회 도구 `_shared/briefing/load.ts`)
- [x] 시험: 함수의 입구 `functions/tests/briefing-functions-test.ts`, 대시보드 통계와 견주기 `briefing-stats-test.ts`, 진짜 로컬 스택의 권한 `briefing-local-test.ts`
- [x] 시연용 지어낸 가구 여섯 곳: 넣는 SQL, 지우는 SQL, 클라우드 준비 순서 ([AI 시연 준비](AI_시연_준비.md)). 시험은 `tests/database/ai_demo_data.test.sql`
- [x] 5단계: 채팅과 같은 조회 도구 다섯 개를 MCP로 여는 읽기 전용 `mcp` 함수 (`functions/mcp/`, 시험 `functions/tests/mcp-test.ts`). 시연 순서는 위 문서 9절
- [ ] 후속: 대시보드 화면 (조성은 님, 호출 안내는 위 문서 7절), 클라우드 비밀값, I3에 넣기 (프론트 합의)

### P1·P2

- [x] B10: 기상청 특보 연동. 폭염·한파 특보 중이면 온도 알림을 기관 단계로 올린다. 규칙, 운영 질의, 시연 방법은 [B10_특보.md](B10_특보.md)에 있다. 시험은 `tests/database/b10_weather.test.sql`과 `functions/tests/weather-test.ts`
- [ ] B10 후속: 기상청 키를 넣고 실제 응답과 대시보드 표시를 확인한다 (B10 문서 8절)
- [ ] B11: 통계 (월 알림 수, 확인까지 걸린 시간, 오탐 비율)
- [ ] B12: 원본 보관 기간과 삭제 (기간은 동의서 작성 때 확정. 그때까지는 지우지 않는다, 2026.12.16 결정)

### AI

A1~A4의 기능 목록은 [software/ai/docs/README.md](../../ai/docs/README.md)에 있다. 앱·대시보드에 보이는 AI 결과(A1 집계, A3 상담 권장)는 이 폴더의 마이그레이션과 시험에 넣고 B2 절의 권한 규칙을 따른다.

## 커밋 규칙

- 위 목록의 항목 하나를 커밋 하나로 올린다. 문서 수정, 리팩터링, 시험 추가는 따로 커밋해도 된다.
- 메시지는 [CONTRIBUTING.md](../../../CONTRIBUTING.md) 3절(Conventional Commits, 유형은 영어, 설명은 한국어)을 따른다. 범위는 `backend`, `ai`를 쓴다.

## 참고

- [우아한테크코스 프리코스 과제 진행 요구 사항 (java-baseball-6)](https://github.com/woowacourse-precourse/java-baseball-6): "기능을 구현하기 전 `docs/README.md`에 구현할 기능 목록을 정리해 추가한다."
- B2 접근 제어: Supabase [Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security) (`(select auth.uid())`, `to authenticated`, 노출되지 않는 schema의 `security definer` 함수), [Column Level Security](https://supabase.com/docs/guides/database/postgres/column-level-security), [Testing Your Database](https://supabase.com/docs/guides/database/testing) (pgTAP, `supabase test db`)
