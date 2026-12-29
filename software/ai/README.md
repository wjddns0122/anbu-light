# AI (구승민)

기기 원본 기록(`records`)으로 이상 판정을 돕는다. 지금 목표는 규칙 + 개인 기준값이다. 실제 어르신 데이터와 라벨이 없으므로 학습 모델의 성능은 데이터가 쌓이기 전에는 주장하지 않는다 (PRD 6.2 "AI 주장 범위").

## 먼저 읽기 (30분)

1. [PRD](../../docs/PRD.md) 5장 시나리오(S2 무동작, S4 온도), 6.2 기능 A1~A4, 7장 개인정보, 11장 시범 운영에서 잴 것
2. [share_ai/README.md](../../hardware/share_ai/README.md) 5장 기록 종류와 판정값, 6장 학습 데이터(전처리 예시, 한계)
3. [백엔드 역할 안내](../backend/README.md)의 "알림 만들기 기준", [백엔드 기능 목록](../backend/docs/README.md)의 B1(종료 사유)과 B2(권한 규칙)
4. [docs/참고자료.md](../../docs/참고자료.md)의 "AI (무동작 이상 판정)"
5. [AI의 한계와 개인정보 대책](docs/AI의_한계와_개인정보_대책.md): AI가 틀린 예와 바꾼 설계, 개인정보 위험과 대책, 발표에 옮길 문장

## 할 일

| 순서 | 할 일 | 끝 | ID |
|---|---|---|---|
| 1 | `records` → 시간대별 움직임 횟수·온습도 최저/평균/최고 (앱·대시보드 그래프 F8에도 쓴다) | 12.17 | A1 |
| 2 | 시범 운영 오탐·미탐 분석 → 판정값 조정 | 1.11 | A4 |
| 3 | 개인 기준값: 처음 14일은 8시간, 이후 최근 14일 낮 최장 무동작 + 여유, 4~12시간으로 제한. 결과는 생활 시간의 "확인 시작"(4·6·8·12시간)으로 고를 값의 제안이다. 시간대별·평일/주말별 비교는 표본이 모자라 하지 않는다 | 1.14 | A2 |
| 4 | 활동 감소 → 대시보드 "상담 권장" | P2 | A3 |

- 기한은 PRD 10장을 따른다. 시범 운영은 12.30에 시작하고 보호자·담당자 역할은 1.11까지다(PRD 6.4). A2에 필요한 14일 데이터는 1.13 이후에 모이고, A4(1.11)는 그보다 먼저 끝난다. A2는 A4와 같은 CSV로 돌린다. 시범 운영은 13일이라 규칙대로의 값은 8시간이고, 보고서가 지금까지의 자료로 미리 계산한 값을 따로 보인다. **실행 순서와 값을 바꾸는 법은 [docs/A2_개인_기준값.md](docs/A2_개인_기준값.md)에 있다.** 내보낸 파일은 A4와 A2를 모두 돌린 뒤에 지운다. A4는 시범 운영 기간의 원본 기록, 기기 배정, 생활 시간, 알림, 처리 기록을 CSV로 내보내 쓴다. **실행 순서(내보내기 → 두는 곳 → 명령 → 읽는 법 → 지우기)는 [docs/A4_시범운영_분석.md](docs/A4_시범운영_분석.md)에 있다.**
- 구현 단위의 목록은 [docs/README.md](docs/README.md)에 있다.

## 코드 위치

| 무엇 | 위치 | 이유 |
|---|---|---|
| 파이썬 분석: 전처리, 기준값 계산 실험, 오탐·미탐 분석 | `software/ai/` | 운영 서버에서 돌지 않는다 |
| 앱·대시보드에 보이는 결과: A1 집계, A3 상담 권장 | `software/backend/supabase/` (`migrations/`, `tests/database/`) | 앱·대시보드는 표·뷰와 DB 함수로만 읽는다(PRD 8장 I3). 서버에서 코드가 도는 곳은 DB(SQL)와 Edge Function(TypeScript)뿐이다. [백엔드 기능 목록](../backend/docs/README.md) B2 절의 권한 규칙을 따르고, 권한 시험(`b2_tables`, `b2_rpc`)에도 넣는다 |
| 가구마다의 확인 시작(무동작 판정값)과 주무시는 시간 | 생활 시간 설정 (B14, 앱 F14, 대시보드 F15) | 사람이 화면에서 고르면 서버 응답(I2 `settings`)으로 기기에 닿는다 (PRD D23). AI 코드는 값을 제안만 하고 바꾸지 않는다 |
| 그 밖의 기기 판정값 (온도, 질문 횟수 등) | 펌웨어 (`hardware/`, 노정운) | 펌웨어 상수다. 바꾸려면 하드웨어 담당과 정한다 |

- 가지는 `ai/번호-주제`(예: `ai/a1-hourly-activity`), 커밋 범위는 `ai`다 ([CONTRIBUTING.md](../../CONTRIBUTING.md) 2·3절). DB 쪽 AI 작업도 `ai/` 가지에서 `software/backend/supabase/`를 고친다.
- A1은 DB의 요약 표 `hourly_activity`로 만들고, 예약 작업(Supabase Cron)이 1분마다 원본에서 다시 계산한다. 화면에 보여 주려면 DB 객체여야 하기 때문이다. 상세 설계와 시험 통과 기준은 [docs/A1_시간대별_집계_설계.md](docs/A1_시간대별_집계_설계.md)에 있다. 열 이름과 화면 표시 규칙은 I3 회의에서 설계 3절·5.3절대로 합의했고, PR #28(I3 제안) 병합으로 확정된다. 출력 모양의 예시는 [frontend/mock/data.json](../frontend/mock/data.json)의 `hourly_activity_example`이며, 설계 12절 8번의 열을 더하도록 프론트에 요청했다.

## 데이터와 개인정보

움직임 시각은 생활 패턴이 드러나는 개인정보다. 이 저장소는 공개 저장소다.

- 지금 실제 데이터는 없다. 있는 것은 시험 모드 기록뿐이고, 시범 운영(12.30~)부터 쌓인다. 시험과 예시에는 지어낸 값인 [sample_records.jsonl](../../hardware/share_ai/sample_records.jsonl)만 쓴다.
- 클라우드 `records`의 열람 권한이나 내보낸 파일은 팀장에게 요청한다 ([share_ai/README.md](../../hardware/share_ai/README.md) 3장).
- 내보낸 기록과 중간 파일은 `software/ai/data/`에, 분석 결과(그래프·표)는 `software/ai/out/`에 둔다. 명령은 저장소 루트에서 실행하므로, 분석 코드는 저장 위치를 이 두 폴더로 적는다 (예: `pathlib.Path(__file__).resolve().parent / "out"`).
- 이 폴더의 [.gitignore](.gitignore)는 허용 목록이다. 코드와 문서(`.py`, `.md`, `requirements*.txt`, `.python-version`, `.gitignore`)만 올라가고, 데이터·압축·그림·노트북 같은 나머지 파일은 모두 막는다. `data/`·`out/`·`voice_src/`·`.venv/`라는 이름의 폴더는 깊이와 상관없이 안의 코드까지 막으므로, 코드·시험 폴더 이름으로 쓰지 않는다. 새 종류의 파일을 올려야 하면 `.gitignore`에 예외를 더하고 PR에서 리뷰받는다.
- 시험·검증용 자료도 올리지 않는다. 지어낸 시험 자료(`.json`, `.jsonl`)와 `fixtures/`·`testdata/` 폴더, 시험 도구 산출물(`.pytest_cache/`, `htmlcov/` 등), 다른 이름의 가상 환경과 빌드 결과(`venv/`, `env/`, `.tox/`, `build/`, `dist/`)를 `.gitignore`가 막는다. 시험 입력은 지어낸 값인 [sample_records.jsonl](../../hardware/share_ai/sample_records.jsonl)을 읽거나 시험 코드 안에서 값으로 만든다.
- 노트북은 올리지 않는다. 셀 출력에 기록이 남는다. 올릴 분석은 `.py`로 쓰고, 실제 기록을 화면이나 로그에 출력하지 않는다.
- 실제 기록을 Claude 같은 AI 도구의 채팅에 붙여 넣거나 읽히지 않는다. [.claude/settings.json](../../.claude/settings.json)이 Claude의 파일 읽기 도구로 `data/`·`out/`과 노트북을 읽는 것을 막지만, 셸 명령(`cat`, 파이썬 출력 등)으로 읽는 것은 막지 못한다.
- 로컬 DB의 `seed.sql`에도 실제 기록을 넣지 않는다 (`seed.sql`은 저장소에 올라간다).
- 실제 기록으로 만든 그래프·표는 동의 범위 안에서만 쓴다. 보관 기간은 B12(동의서)에서 정한다. 정해지기 전에는 분석이 끝나면 내보낸 파일을 지운다.
- 라벨이 없다. 알림 종료 사유(정상, 외출, 병원, 119 이송, 기기 문제, 오작동)를 라벨로 쓴다 (B1 `alerts.close_reason`). 시험 알림(`alerts.test_mode`)은 라벨에서 뺀다. `temp_normal`로 자동으로 닫힌 온도 알림의 `normal`은 사람이 정한 사유가 아니므로 나눠 센다. 서버가 자동으로 닫을 때 남기는 시스템 "종료" 처리 기록으로 가른다 ([A4 분석](docs/A4_시범운영_분석.md) 7절).
- 데이터가 비면 "움직임 없음"이 아니라 끊김일 수 있다. 기기가 살아 있었는지는 5분 칸 단위로 먼저 본다. 실제 모드 기록(`env`·`motion`·`sht31_error`)이 없는 칸과, 같은 부팅의 `seq` 빈 번호로 기록이 빠졌을 수 있는 칸(유실 칸)은 끊김으로 보고 무동작으로 세지 않는다 ([A1 설계](docs/A1_시간대별_집계_설계.md) 5절). [share_ai/README.md](../../hardware/share_ai/README.md) 6장(`env`·`sht31_error`로 확인)과 다른 점은 A1 설계 10절에 적었다.

## 개발 환경

Python 3.14와 [requirements.txt](requirements.txt)의 패키지를 쓴다. 버전은 [.python-version](.python-version)에도 적었다.

명령은 저장소 루트에서 실행한다. 처음 한 번 가상 환경(`software/ai/.venv`, 저장소에 올라가지 않음)을 만든다.

```bash
python3.14 -m venv software/ai/.venv
software/ai/.venv/bin/python -m pip install -r software/ai/requirements.txt
software/ai/.venv/bin/python -m pip check
```

`pip check`가 `No broken requirements found.`를 내면 준비가 끝난 것이다. 그다음부터는 `source software/ai/.venv/bin/activate`로 켜고 `deactivate`로 끈다.

### Python 3.14가 없을 때 (관리자 권한 없는 Intel Mac)

macOS 13의 기본 `python3`는 3.9(지원 종료)이고, Intel Mac에서는 Homebrew를 쓸 수 없다 ([백엔드 기능 목록](../backend/docs/README.md)의 "Homebrew·Docker Desktop을 쓸 수 없을 때"). 이때는 [uv](https://docs.astral.sh/uv/)로 Python을 `~/.local`에 설치한다. 관리자 권한은 필요 없다. uv는 배포처가 함께 올린 체크섬으로 확인하고, 체크섬이 `OK`일 때만 설치한다. 아래 버전은 2026-12-04 macOS 13 Intel Mac에서 확인했다.

아래 블록을 같은 터미널에서 차례로 실행한다. 먼저 내려받을 임시 폴더로 옮긴다.

```bash
mkdir -p ~/.local/bin && cd "$(mktemp -d)"
```

uv 0.13.9

```bash
curl -fsSLO https://github.com/astral-sh/uv/releases/download/0.13.9/uv-x86_64-apple-darwin.tar.gz
curl -fsSLO https://github.com/astral-sh/uv/releases/download/0.13.9/uv-x86_64-apple-darwin.tar.gz.sha256
shasum -a 256 -c uv-x86_64-apple-darwin.tar.gz.sha256 && tar -xzf uv-x86_64-apple-darwin.tar.gz && install -m 755 uv-x86_64-apple-darwin/uv uv-x86_64-apple-darwin/uvx ~/.local/bin/
```

Python 3.14.10. uv가 내려받은 파일을 스스로 확인한 뒤 `~/.local/share/uv/python`에 풀고, `~/.local/bin/python3.14`를 만든다.

```bash
~/.local/bin/uv python install 3.14.10
```

`~/.zshrc`에 `export PATH="$HOME/.local/bin:$PATH"`가 없으면 한 줄 넣고 터미널을 다시 연다. 그다음 저장소 루트로 돌아가 위의 가상 환경 명령을 실행한다.

- Python이나 패키지 버전을 바꿀 때는 `requirements.txt`, `.python-version`, 이 절을 같은 PR에서 함께 바꾼다.
- `requirements.txt`에는 직접 쓰는 패키지만 `==`로 고정한다. 의존 패키지(numpy 등)는 pip가 고른다. 2026-12-04에는 pandas 3.1.1과 함께 numpy 2.5.5, python-dateutil 4.0.0, tzdata 2026.6이 설치됐다.

## 검증

검증은 저장소의 시험 파일과 각 도구의 표준 명령으로만 한다 ([CONTRIBUTING.md](../../CONTRIBUTING.md) 5절). 외부 내용(패키지 배포처, 클라우드 데이터 등)을 확인하는 스크립트나 검증만을 위한 별도 파이썬 코드는 저장소 안에도 밖에도 만들지 않는다. 패키지는 `pip index versions`, `pip check` 같은 pip 명령으로, 무시 규칙은 `git check-ignore -v --no-index`로 확인한다.

시험은 표준 라이브러리 `unittest`로 쓴다. 따로 설치할 시험 도구가 없다. 저장소 루트에서 다음을 실행한다.

```bash
software/ai/.venv/bin/python -m unittest discover -s software/ai -v
```

- 가상 환경을 켰으면 `python -m unittest discover -s software/ai -v`로 써도 같다. [CONTRIBUTING.md](../../CONTRIBUTING.md) 5절 검증 표와 CI가 이 모양으로 쓴다.
- 시험 파일은 `software/ai/test_*.py`다. 시험 입력은 시험 코드 안에서 [synthetic_records.py](synthetic_records.py)와 [a4_synthetic.py](a4_synthetic.py)로 지어내거나 [sample_records.jsonl](../../hardware/share_ai/sample_records.jsonl)을 읽는다. 시험 자료 파일은 올리지 않는다.
- CI는 [.github/workflows/ai.yml](../../.github/workflows/ai.yml)이다. `software/ai/`나 `sample_records.jsonl`이 바뀐 PR과 `main` 반영 때 같은 명령을 돌린다. Actions 기록은 공개되므로 CI 시험은 지어낸 값으로만 돌리고, 클라우드 키를 저장소 비밀값으로 넣지 않는다.

## 참고

- [docs/참고자료.md](../../docs/참고자료.md)의 "AI (무동작 이상 판정)": Wilhelm & Wahl 2024 (시간대별·평일/주말별 최댓값 기준, 오경보 약 0.09회/일)
- [venv — 가상 환경 만들기](https://docs.python.org/ko/3/library/venv.html), [pip requirements 파일](https://pip.pypa.io/en/stable/reference/requirements-file-format/)
- [uv: Python 설치](https://docs.astral.sh/uv/guides/install-python/)
