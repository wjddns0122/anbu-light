#!/usr/bin/env python3
"""Wi-Fi 비밀번호를 secrets.h에 적는다. 직접 실행해서 입력한다. 입력한 글자는 화면에 보이지 않는다."""
import getpass
import pathlib
import re
import sys

PATH = pathlib.Path(__file__).resolve().parent / "firmware" / "anbu_light" / "secrets.h"


def main():
    password = getpass.getpass("Wi-Fi 비밀번호 입력 후 Enter (화면에 안 보임): ")
    if len(password) < 8:
        sys.exit("8자보다 짧다. 저장하지 않았다.")
    escaped = password.replace("\\", "\\\\").replace('"', '\\"')
    text, count = re.subn(
        r'^(const char \*WIFI_PASSWORD = )"(?:[^"\\]|\\.)*"',
        lambda m: f'{m.group(1)}"{escaped}"',
        PATH.read_text(encoding="utf-8"),
        flags=re.M,
    )
    if count != 1:
        sys.exit("secrets.h에서 WIFI_PASSWORD 줄을 찾지 못했다.")
    PATH.write_text(text, encoding="utf-8")
    print("저장했다.")


if __name__ == "__main__":
    main()
