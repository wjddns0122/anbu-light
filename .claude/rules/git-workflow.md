# Git 작업 순서

가지·커밋·PR·검증 형식의 기준은 `CONTRIBUTING.md`다. 여기에는 Claude가 지킬 순서를 적는다.

- `main`에 직접 커밋·푸시하지 않는다 (`.claude/hooks/guard.py`가 막는다).
  - 예외: 보호자 앱(`software/frontend/app/`)만 바꾸는 커밋은 담당(김용현)이 `main`에 바로 커밋·푸시할 수 있다. 푸시 전에 `flutter analyze`를 통과시킨다. 훅이 아직 막으므로 훅을 고친 뒤에 적용된다.
- 가지 이름은 `역할/번호-주제`. 역할은 `hw` `fe` `be` `ai` `docs`, 번호는 PRD 번호이고 없으면 뺀다 (예: `be/b2-rls`, `docs/dev-conventions`). 로컬과 원격 가지 이름을 같게 둔다. 변경은 PR로.
- 다른 담당 폴더를 고치기 전에 사용자에게 확인한다 (`hardware/`·`docs/` 노정운, `software/frontend/app/` 김용현, `software/frontend/dashboard/` 조성은, `software/ai/`·`software/backend/` 구승민, `research/` 조사).
- 약속 변경은 먼저 묻는다: `hardware/share_ai/openapi.yaml`(I1)은 하드웨어·백엔드 둘 다 승인, I2·I3와 `docs/PRD.md` 9장 결정은 팀장 승인.
- 공용 규칙(`CONTRIBUTING.md` 4절: 루트 파일, `.claude/`, 파트별 CI를 뺀 `.github/`)을 고치기 전에도 사용자에게 확인한다. 팀장 승인 항목이다.
- 커밋은 사용자가 요청할 때만 한다. 커밋 전에 `git status`로 비밀 파일과 `data/` 폴더가 없는지 본다.
- 커밋 메시지는 `유형(범위): 한국어 한 줄 설명`과 바꾼 이유를 적은 본문 (Conventional Commits, `CONTRIBUTING.md` 3절).
- PR 본문은 `.github/pull_request_template.md`의 칸을 모두 채운다.
- 검증은 저장소의 시험과 표준 명령(`CONTRIBUTING.md` 5절)으로만 한다. 저장소 밖에 임시 검증 스크립트를 만들지 않는다. 이 컴퓨터에서 못 돌리면 그렇다고 말하고 CI 결과로 확인한다.
