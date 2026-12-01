#!/usr/bin/env python3
"""PreToolUse 훅. CLAUDE.md의 '금지' 항목을 도구 호출 단계에서 막는다.

- main 브랜치에서 git commit / git push 차단 (가지 + PR만 허용)
- git add -f 차단 (.gitignore가 막은 비밀·개인정보 파일 강제 추가)
- 비밀 파일(secrets.h, .env 등)을 Claude가 직접 쓰는 것 차단

차단하면 exit 2 + stderr 메시지. 입력이 이상하면 막지 않는다(fail-open).
"""
import fnmatch
import json
import os
import re
import subprocess
import sys

SECRET_GLOBS = [
    "secrets.h", ".env", ".env.*", "*service-account*.json",
    "google-services.json", "GoogleService-Info.plist",
    "*.jks", "*.keystore", "key.properties",
]
SECRET_OK = ("*.example.h", ".env.example", "*.example.*")
PROTECTED = {"main", "master"}


def block(msg):
    print(f"[안부등 가드] {msg}", file=sys.stderr)
    sys.exit(2)


def current_branch(cwd):
    try:
        out = subprocess.run(
            ["git", "rev-parse", "--abbrev-ref", "HEAD"],
            cwd=cwd, capture_output=True, text=True, timeout=5,
        )
        return out.stdout.strip()
    except Exception:
        return ""


def check_bash(cmd, cwd):
    # heredoc 본문과 따옴표 안의 문구(커밋 메시지, PR 본문 등)는 무시하고 명령 구조만 본다
    bare = re.sub(r"<<-?\s*(['\"]?)(\w+)\1[^\n]*\n.*?\n[ \t]*\2[ \t]*(?=\n|$)",
                  "", cmd, flags=re.S)
    bare = re.sub(r"'[^']*'|\"[^\"]*\"", "", bare)
    if re.search(r"\bgit\s+add\b[^|;&]*\s(-f|--force)\b", bare):
        block("git add -f 금지. .gitignore가 막은 파일(비밀·개인정보)은 올리지 않는다.")
    if re.search(r"\bgit\s+(commit|push)\b", bare):
        if current_branch(cwd) in PROTECTED:
            block("main에 직접 커밋·푸시하지 않는다. 가지(hw/, fe/, be/, ai/, docs/)를 만들어 PR로 올린다.")
    if re.search(r"\bgit\s+push\b[^|;&]*(\s|:)(main|master)\b", bare):
        block("main으로 푸시하지 않는다. PR을 쓴다.")


def check_file(path):
    base = os.path.basename(path)
    if any(fnmatch.fnmatch(base, g) for g in SECRET_OK):
        return
    if any(fnmatch.fnmatch(base, g) for g in SECRET_GLOBS):
        block(f"{base}는 비밀 파일이라 직접 쓰지 않는다. 예시 파일(.example)을 고치고, "
              "값은 사용자가 직접 넣게 안내한다 (Wi-Fi: hardware/set_wifi_password.py).")


def main():
    try:
        data = json.load(sys.stdin)
    except Exception:
        return
    tool = data.get("tool_name", "")
    inp = data.get("tool_input", {}) or {}
    cwd = data.get("cwd") or os.getcwd()
    if tool == "Bash":
        check_bash(inp.get("command", ""), cwd)
    elif tool in ("Edit", "Write", "NotebookEdit"):
        p = inp.get("file_path") or inp.get("notebook_path") or ""
        if p:
            check_file(p)


main()
