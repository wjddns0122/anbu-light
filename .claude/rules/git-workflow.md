# Git 작업 순서

- `main`에 직접 커밋·푸시하지 않는다 (`.claude/hooks/guard.py`가 막는다).
- 가지 이름은 역할 접두어: `hw/`, `fe/`, `be/`, `ai/`, `docs/` + 짧은 설명 (예: `fe/guardian-app-init`). 변경은 PR로.
- 다른 담당 폴더를 고치기 전에 사용자에게 확인한다 (`hardware/` 노정운, `software/frontend/` 김용현·조성은, `software/backend/` 구승민, `research/` 조사).
- 약속 변경은 먼저 묻는다: `hardware/share_ai/openapi.yaml`(I1)은 하드웨어·백엔드 둘 다 승인, I2·I3와 `docs/PRD.md` 9장 결정은 팀장 승인.
- 커밋은 사용자가 요청할 때만 한다. 커밋 전에 `git status`로 비밀 파일과 `data/` 폴더가 없는지 본다.
- 커밋 메시지는 무엇을 왜 바꿨는지 한 줄 + 필요하면 본문.
