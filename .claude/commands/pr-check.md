---
description: PR 올리기 전 점검 (비밀값·개인정보·가지·담당 폴더·커밋 형식)
---

PR을 올리기 전에 아래를 확인하고 결과를 표로 보고한다. 커밋·푸시는 하지 않는다. 형식의 기준은 `CONTRIBUTING.md`다.

1. `git branch --show-current`: `main`이면 중단하고 가지를 만들라고 안내. 가지 이름이 `hw/ fe/ be/ ai/ docs/` 중 하나로 시작하는지.
2. `git fetch origin` 뒤 `git -c core.quotePath=false status --short`와 `git -c core.quotePath=false diff --name-only origin/<PR base>...HEAD` (base를 모르면 `origin/main`. 로컬 `main`은 오래됐을 수 있어 쓰지 않는다. `--stat`은 긴 경로를 줄이고 기본 설정은 한글 이름을 이스케이프하므로 쓰지 않는다): 다음이 변경 목록에 있으면 위반 — `secrets.h`, `.env*`, `*service-account*.json`, `google-services.json`, `*.jks`, `key.properties`, `hardware/collector/data/`, `software/ai/data/`, `software/ai/out/`, `software/ai/` 아래에서 `software/ai/.gitignore`의 허용 목록(`.py`, `.md`, `requirements*.txt`, `.python-version`, `.gitignore`) 밖의 파일(노트북, 데이터 파일 등), `voice_src/`, `*.jsonl`(`sample_records.jsonl` 제외), `docs/*서명본*`.
3. 변경된 파일 내용에서 비밀값처럼 보이는 문자열(긴 토큰, `service_role`, `SUPABASE_*` 값, Wi-Fi 비밀번호)과 실제 어르신 이름·주소·연락처처럼 보이는 것을 찾는다. 찾으면 값은 출력하지 말고 파일과 줄 번호만 말한다.
4. 변경 파일이 가지 접두어의 담당 폴더 밖이면 알린다 (`hw/`→`hardware/`·`docs/`, `fe/`→`software/frontend/`, `be/`→`software/backend/`, `ai/`→`software/ai/`·`software/backend/`, `docs/`→`docs/`·`research/`). `.github/workflows/<파트>.yml`은 그 파트의 폴더로 본다. 공용 규칙(저장소 루트의 파일, `.claude/`, 그 밖의 `.github/`)은 담당 폴더 밖으로 세지 않고 5단계에서 알린다.
5. `hardware/share_ai/openapi.yaml`(I1), `docs/PRD.md` 8장(약속 I1~I3)이나 9장이 바뀌었으면 승인 필요 항목으로 알린다. 공용 규칙(`CONTRIBUTING.md` 4절)이 바뀌었으면 팀장 승인 항목으로 알린다.
6. `git log --format=%s --no-merges origin/<PR base>..HEAD` (base를 모르면 `origin/main`): 커밋 제목이 모두 `유형(범위): 설명` 또는 `유형: 설명`인지(약속을 깨는 변경은 콜론 앞에 `!`, 예: `feat(backend)!: 설명`), 유형과 범위가 `CONTRIBUTING.md` 3절 목록에 있는지, 설명이 한국어인지.
7. PR 본문을 준비했으면 `.github/pull_request_template.md`의 칸이 모두 채워졌는지 (해당 없는 칸은 "없음").

마지막에 "올려도 됨 / 고칠 것 N개"로 한 줄 결론.
