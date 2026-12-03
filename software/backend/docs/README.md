# 백엔드 기능 목록

[역할 안내](../README.md)와 [PRD](../../../docs/PRD.md) 6.2절의 요구 사항을 구현 단위로 나눈 목록이다. 우아한테크코스 프리코스 방식을 따른다.

- 기능을 구현하기 전에 이 목록에 항목을 먼저 적는다.
- 항목 하나를 커밋 하나로 올리고, 끝난 항목은 같은 커밋에서 `[x]`로 바꾼다.
- 기한은 역할 안내의 표와 PRD 10장을 따른다. 이 문서에는 다시 적지 않는다.

기준: 2026-12-03

## 개발 환경

12.01 논의에 따라 백엔드는 오픈소스 Supabase를 로컬에서 먼저 돌려 개발한다. 클라우드 프로젝트 `anbu-light`와 실제 기기의 전송 주소는 바뀌지 않았다.

| 준비물 | 설치 |
|---|---|
| Docker | Docker Desktop을 켜 둔다. Intel Mac 등에서 설치할 수 없으면 아래 Colima |
| Supabase CLI | `brew install supabase/tap/supabase` (3.5.0에서 확인). Intel Mac 등에서 Homebrew를 쓸 수 없으면 아래 방법 |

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
| Studio (웹 관리 화면) | `http://127.0.0.1:54323` |
| DB | `postgresql://postgres:postgres@127.0.0.1:54322/postgres` |

수신 확인은 기기 없이 한다. 4항목이 모두 `OK`면 통과다.

```bash
DEVICE_TOKEN=local-test-token python3 hardware/share_ai/send_sample.py http://127.0.0.1:54321/functions/v1/ingest
```

`local-test-token`은 로컬 시험용 값이다. `seed.sql`이 이 값의 해시를 시험 기기 `sample-000`으로 넣는다. 실제 기기 토큰은 이 방식으로 넣지 않는다.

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
    ├── functions/ingest/   수신 함수
    ├── migrations/         표 정의와 접근 제어
    ├── tests/database/     DB 시험 (pgTAP)
    └── seed.sql            로컬 시험 기기
```

`functions/ingest/index.ts`와 첫 마이그레이션은 `hardware/cloud/`의 복사본이다. 클라우드에 올라가 있는 것은 `hardware/cloud/` 쪽이므로, 한쪽을 고치면 다른 쪽도 맞춘다. 정식으로 옮길 때는 하드웨어 담당에게 알린다.

## 기능 목록

### B0 기기 수신 `POST /ingest`

- [x] 기기 토큰(`X-Device-Token`)을 SHA-256 해시로 비교해 인증한다
- [x] 성공은 정확히 200을 준다
- [x] `(device_id, boot_id, seq)`가 같은 기록은 한 번만 저장하고, 다시 와도 200을 준다
- [x] 형식이 틀린 기록은 `rejected_records`에 따로 넣고 200을 준다
- [x] 모르는 `type`·`name`·필드도 원문(`data` 열)으로 저장한다
- [x] `test_mode` 표시가 없는 묶음은 시험 기록으로 본다
- [x] 로컬 Supabase에서 `send_sample.py` 4항목을 통과한다
- [ ] 실제 기기의 클라우드 전송을 확인한다 (하드웨어 H2와 함께)
- [ ] 옛 `service_role` 키를 새 secret 키로 바꾼다

예외 상황 (지금 동작)

| 상황 | 응답 |
|---|---|
| POST가 아닌 요청 | 404 |
| 토큰 없음, 틀린 토큰, 없는 기기 | 401 |
| 본문 없음, 64KB 초과 | 413 |
| JSON 오류, `device_id`·`boot_id` 형식 오류, `records`가 배열이 아니거나 60개 초과 | 400 |
| DB 오류 | 500 |

### B1 DB 스키마

- [x] `households`: 가구 별칭, 담당 기관
- [x] `members`, `household_members`: Supabase Auth 사용자, 역할(`guardian`·`staff`), 가구 배정
- [x] `devices`에 가구를 연결한다. 배정 전에도 기기 수신이 가능하다
- [x] `alerts`, `alert_actions`: 알림 상태와 처리 기록. 종료 상태에는 시각과 사유가 필요하며, 사유는 AI 라벨로 쓴다
- [x] `voice_messages`: 가족 음성 파일 경로와 가구별 버전
- [ ] `push_tokens`: 푸시 방식이 정해진 뒤 (PRD D11)

### B2 접근 제어 (RLS)

로그인한 앱 사용자(`authenticated` 역할)는 `household_members`로 연결된 가구의 데이터를 읽기만 한다. 보호자와 담당자 모두 같은 규칙을 따른다. 상태 변경은 B7 함수(RPC)로 연다.

- [x] 보호자는 자기 가구만 본다
- [x] 담당자는 배정된 가구만 본다 (여러 가구 배정 포함)
- [x] 가구에 연결되지 않은 사용자는 자기 `members` 행만 본다. `members` 행이 없는 Auth 사용자와 로그인하지 않은 사용자(`anon`)는 아무것도 읽지 못한다
- [x] 앱 사용자는 표를 직접 추가·수정·삭제하지 못한다
- [x] 기기 토큰 해시(`token_hash`)와 원본 기록(`records`, `rejected_records`와 그 번호 시퀀스)은 앱에 열지 않는다
- [x] 다른 가구 데이터가 보이지 않는지 pgTAP으로 시험한다. 표별 권한, 시스템 처리 이력(`member_id`가 빈 행), 수신 함수(`service_role`)의 쓰기도 함께 확인한다

앱에서 `devices`를 읽을 때는 `select=device_id,household_id`처럼 열 이름을 적는다. `token_hash` 열을 막아 두었기 때문에 `select=*`는 거부된다.

정책은 `private.member_household_ids()` 하나로 사용자가 연결된 가구를 찾는다. 이 함수는 API에 노출되지 않는 `private` schema에 있다. 원본 기록을 화면에 보여 줄 방식은 A1·B7에서 정한다.

Supabase는 `public` schema에 새로 만든 표·뷰·시퀀스·함수를 `anon`·`authenticated`에 기본으로 연다. 새로 만들 때는 B0·B1처럼 권한을 먼저 회수하고, identity 열이 있으면 시퀀스 권한도 회수한다. B0에서 빠졌던 `rejected_records_id_seq`는 B2에서 닫았다. 표와 뷰는 `tests/database/b2_rls.test.sql`의 권한 시험 대상(`b2_tables`)에도 넣는다. 넣지 않으면 시험이 실패한다.

### B3 알림 생성과 I2 응답

- [ ] `emergency`가 오면 보호자와 기관에 동시에 알린다
- [ ] `check_no_response`가 오면 보호자에게 알린다
- [ ] `temp_high`·`temp_low`가 오면 보호자에게 알리고, `temp_normal`이 오면 해소로 표시한다
- [ ] 늦게 도착한 비상도 알린다. 발생 시각(`t_ms`)과 받은 시각을 함께 저장한다
- [ ] `test_mode` 기기의 알림에는 시험 표시를 붙인다
- [ ] I2를 하드웨어와 확정한다. `notified: true`의 기준, 다시 보낸 기록에 대한 응답, `check_ok_late`가 왔을 때의 처리를 함께 정한다

### B4·B5 예약 작업 (1분)

- [ ] 보호자가 30분 동안 확인하지 않으면 기관 단계로 올린다
- [ ] 수신이 끊기면 10분 뒤 `offline`으로 표시하고, 1시간 뒤 보호자, 6시간 뒤 기관에 알린다 (PRD D5)

### B6 푸시

- [ ] 푸시 방식을 정한다 (PRD D11. Firebase 프로젝트를 만들지 않으므로 FCM은 쓰지 않는다)
- [ ] 발송 함수를 만든다

### B7 대시보드 조회 (I3)

- [ ] 가구 상태·우선순위 뷰를 만든다 (`emergency` > `alert` > `offline` > `checking` > `normal`)
- [ ] 상태 변경 함수를 만든다 (`ack_alert`, `close_alert(reason)` 등)
- [ ] 필드 이름을 `software/frontend/mock/data.json`과 맞춘다

### B8·B9 음성과 기기 등록

- [ ] B8: 가족 음성을 저장하고, 기기가 내려받을 만료 있는 주소를 준다
- [ ] B9: QR의 기기 ID로 기기를 가구에 등록한다

### P1·P2

- [ ] B10: 기상청 특보 연동
- [ ] B11: 통계 (월 알림 수, 확인까지 걸린 시간, 오탐 비율)
- [ ] B12: 원본 보관 기간과 삭제 (기간은 동의서 작성 때 확정)

### AI

- [ ] A1: `records` → 시간대별 활동·온습도 집계 뷰
- [ ] A2: 개인 기준값 (시범 운영 14일 데이터 필요)
- [ ] A3: 활동 감소 → 대시보드 "상담 권장" (P2)
- [ ] A4: 시범 운영 오탐·미탐 분석, 판정값 조정

## 커밋 규칙

- 위 목록의 항목 하나를 커밋 하나로 올린다. 문서 수정, 리팩터링, 시험 추가는 따로 커밋해도 된다.
- 메시지는 AngularJS 커밋 규칙을 따른다: `<type>(<scope>): <subject>`
  - type: `feat`, `fix`, `docs`, `style`, `refactor`, `test`, `chore`
  - scope: `backend`, `ai`
  - subject: 영어 명령형 현재 시제, 첫 글자 소문자, 마침표 없음
  - 본문에는 바꾼 이유를 적는다. [git-workflow](../../../.claude/rules/git-workflow.md)의 "무엇을 왜 바꿨는지 한 줄 + 필요하면 본문"과 같은 뜻이다.

## 참고

- [우아한테크코스 프리코스 과제 진행 요구 사항 (java-baseball-6)](https://github.com/woowacourse-precourse/java-baseball-6): "기능을 구현하기 전 `docs/README.md`에 구현할 기능 목록을 정리해 추가한다."
- [AngularJS Git Commit Message Conventions](https://gist.github.com/stephenparish/9941e89d80e2bc58a153)
- B2 접근 제어: Supabase [Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security) (`(select auth.uid())`, `to authenticated`, 노출되지 않는 schema의 `security definer` 함수), [Column Level Security](https://supabase.com/docs/guides/database/postgres/column-level-security), [Testing Your Database](https://supabase.com/docs/guides/database/testing) (pgTAP, `supabase test db`)
