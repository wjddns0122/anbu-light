# 작업 관례

가지·커밋·PR·검증은 사람이 오래 써 온 관례를 따르고, 이 문서 하나에 모아 둔다. 사람이 하든 AI 도구가 하든 같은 형식을 쓴다. 바꾸려면 팀장에게 먼저 묻는다 (PRD 9장 D12).

비밀값·개인정보 규칙은 [README.md](README.md)의 작업 규칙을, 폴더별 담당은 README.md의 역할 표를 따른다. 역할 표에 없는 `research/`(조사 자료)는 `docs/` 가지에서 고친다.

## 1. 개발 방식: V 모델

왼쪽 단계에서 문서를 쓰고, 같은 높이의 오른쪽 시험으로 확인한다.

| 단계 | 문서 (왼쪽) | 짝이 되는 시험 (오른쪽) |
|---|---|---|
| 요구 사항 | [PRD](docs/PRD.md) 5장 시나리오 S1~S6, 6장 기능, 7장 비기능 | 인수 시험: 시나리오 시연, 시범 운영 지표 (PRD 11장) |
| 시스템 설계 | PRD 8장 약속 I1~I3와 공통 용어, [software/설계.md](software/설계.md) | 통합 시험: 통합 테스트 1·2 (PRD 10장). I1은 `send_sample.py` |
| 상세 설계 | 역할별 README, 기능 목록 (예: [백엔드](software/backend/docs/README.md)), 화면 설계서 (F1), [hardware/배선.md](hardware/배선.md) | 단위 시험: 5절의 명령, 부품 점검 ([hardware/test/](hardware/test/README.md)) |
| 구현 | 코드 | 단위 시험부터 위로 올라가며 확인한다 |

- 구현하기 전에 문서를 먼저 쓰고, 시험의 통과 기준도 같이 적는다.
- PRD 번호(H2, B2, F3, I2, S3 등)를 커밋 본문과 PR에는 그대로, 가지와 시험 파일 이름에는 소문자로(`b2`) 쓴다. 요구 사항에서 시험까지 번호로 따라갈 수 있게 한다.
- 왼쪽 문서를 바꾸면 짝이 되는 시험도 같은 PR에서 고친다.

## 2. 가지

GitHub Flow를 쓴다. `main`에는 PR로만 합친다.

- 이름: `역할/번호-주제`. 역할은 `hw` `fe` `be` `ai` `docs`, 번호는 PRD 번호(없으면 뺀다), 주제는 영어 소문자와 `-`로 쓴다 (예: `be/b2-rls`, `fe/f3-family-status`, `docs/dev-conventions`).
- 로컬 가지와 원격 가지의 이름을 같게 둔다.
- 앞 PR이 합쳐지기 전에 이어서 작업할 때는 앞 가지에서 새 가지를 만들고, PR의 base를 앞 가지로 둔다. 앞 PR이 합쳐지면 base를 `main`으로 바꾼다.

## 3. 커밋

[Conventional Commits 1.0.0](https://www.conventionalcommits.org/ko/v1.0.0/)을 따른다. 유형은 영어로, 설명은 한국어로 쓴다.

```text
feat(backend): B2 접근 제어(RLS)와 DB 시험 추가

로그인한 앱 사용자는 household_members로 연결된 가구의 데이터만 읽는다.
(본문에는 무엇을 왜 바꿨는지와 관련 PRD 번호를 쓴다)
```

- 형식: `유형(범위): 설명`. 여러 파트에 걸친 변경은 범위를 뺀다 (`docs: …`).
- 유형: `feat` 기능 추가, `fix` 버그 수정, `docs` 문서, `test` 시험, `refactor` 동작이 같은 코드 정리, `style` 서식, `ci` CI 설정, `build` 빌드·의존성, `chore` 그 밖의 일
- 범위: `hardware`, `frontend`, `backend`, `ai`
- 설명: 한국어 한 줄, 50자 안팎. 마침표 없이 "…추가", "…수정"처럼 끝낸다.
- 본문: 한 줄 띄우고 바꾼 이유를 쓴다.
- 약속(I1~I3)을 깨는 변경은 범위 뒤, 콜론 바로 앞에 `!`를 붙이고 (`feat(backend)!: …`, 범위가 없으면 `feat!: …`), 본문 아래 꼬리말에 `BREAKING CHANGE: 바뀐 내용`을 쓴다.
- 커밋 하나에 일 하나. 기능 목록이 있는 파트는 항목 하나를 커밋 하나로 올린다.

## 4. Pull Request

- 본문은 [PR 양식](.github/pull_request_template.md)의 칸을 모두 채운다. 해당 없는 칸에는 "없음"이라고 쓴다.
- 제목은 커밋 제목과 같은 형식으로 쓴다. 커밋이 하나면 그 제목을 그대로 쓴다.
- 파트마다 분야가 달라서 **자기 PR은 담당이 스스로 리뷰하고 합친다** (팀장 결정, 2026-12-07). 합치기 전에 5절의 시험과 CI를 통과시키고, `main`과 충돌이 없는지 확인한다. 다른 사람의 PR은 합치지 않는다.
- 다른 담당 폴더를 고쳤으면 그 담당을 리뷰어로 넣고, 그 담당이 승인한 뒤에 합친다.
- 약속(PRD 8장 I1~I3), PRD 9장 결정, 공용 규칙을 바꾸면 양식의 "승인이 필요한 변경"에 적고, 승인할 사람을 리뷰어로 넣는다. 약속과 결정의 승인자는 PRD 8장 표와 9장을 따르고, 공용 규칙은 팀장이 승인한다.
- 공용 규칙은 어느 파트에도 속하지 않는 파일이다: 저장소 루트의 파일(`README.md`, `CLAUDE.md`, 이 문서, `.gitignore`), `.claude/`, 파트별 CI를 뺀 `.github/`. 파트별 CI(`.github/workflows/<파트>.yml`)는 그 파트에 속하고, 그 파트의 담당이 고친다.
- CI가 실패하면 고친 뒤에 합친다. `main` 보호 규칙은 아직 켜지 않았으므로 합치는 사람이 확인한다.
- Claude Code를 쓰면 PR을 올리기 전에 `/pr-check`로 점검한다.

## 5. 검증

검증은 저장소에 있는 시험과 각 도구의 표준 명령으로만 한다. 저장소 밖에 임시 스크립트나 일회용 검증 코드를 만들지 않는다. 새 검증이 필요하면 시험 파일로 저장소에 넣어 같이 리뷰받는다.

| 파트 | 명령 (저장소 루트에서) | CI |
|---|---|---|
| 백엔드 DB | 로컬 Supabase를 켠 뒤 `supabase test db --workdir software/backend` (준비는 [백엔드 기능 목록](software/backend/docs/README.md)의 개발 환경) | `backend.yml` |
| 기기 → 서버 수신 (I1) | 로컬 Supabase를 켠 뒤 `DEVICE_TOKEN=local-test-token python3 hardware/share_ai/send_sample.py http://127.0.0.1:54321/functions/v1/ingest` (같은 문서) | 없음 |
| AI 분석 (파이썬) | 가상 환경(`software/ai/.venv`)을 켠 뒤 `python -m unittest discover -s software/ai -v` (준비는 [AI 역할 안내](software/ai/README.md)의 개발 환경) | `ai.yml` |
| 보호자 앱 | `software/frontend/app/`에서 `flutter analyze`, `flutter test` | 담당이 추가 |
| 기관 대시보드 | `software/frontend/dashboard/`에서 `npm ci`, `npm run lint`, `npm test`, `npm run build` | 담당이 추가 |
| 펌웨어 | `arduino-cli compile --fqbn esp32:esp32:esp32:PartitionScheme=huge_app hardware/firmware/anbu_light` (`secrets.h`·`voice.h` 준비는 [hardware/README.md](hardware/README.md), 파티션은 [hardware/데이터_약속.md](hardware/데이터_약속.md)) | 담당이 추가 |
| 기기 실물 | [hardware/test/README.md](hardware/test/README.md)의 점검 순서 | 사람이 확인 |

- CI는 파트마다 `.github/workflows/<파트>.yml` 하나를 둔다. 각 담당이 자기 파트의 CI를 만들고 고친다.
- 이 표의 명령을 바꾸면 같은 PR에서 CI도 고친다.
- 자기 컴퓨터에서 못 돌리는 시험(예: Docker가 없는 컴퓨터의 DB 시험)은 PR의 CI 결과로 확인하고, PR 양식의 "시험" 칸에 그렇게 적는다.

## 6. AI 도구

- AI 도구(Claude Code 등)로 작업해도 이 문서의 형식을 그대로 쓴다. 세션마다 새 형식을 만들지 않는다.
- AI가 만든 코드와 문서도 5절의 시험과 같은 리뷰를 거친다.
- PR 양식의 "AI 사용" 칸에 단계(설계·개발·테스트·분석·결과물), 도구, 맡긴 일, 사람이 고친 것을 적는다. 팀장이 이를 모아 [docs/AI_활용기록.md](docs/AI_활용기록.md)에 정리한다 (PRD 6.4).

## 참고

- [V-model (software development)](https://en.wikipedia.org/wiki/V-model_(software_development))
- [GitHub Flow](https://docs.github.com/ko/get-started/using-github/github-flow)
- [Conventional Commits 1.0.0](https://www.conventionalcommits.org/ko/v1.0.0/)
- [리포지토리용 끌어오기 요청 템플릿 만들기](https://docs.github.com/ko/communities/using-templates-to-encourage-useful-issues-and-pull-requests/creating-a-pull-request-template-for-your-repository)
