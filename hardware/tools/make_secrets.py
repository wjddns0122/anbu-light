"""기기 한 대 전용 secrets.h를 저장소 밖에 만든다. 토큰은 화면에 보이지 않게 입력받고, 출력하지 않는다.

    python3 hardware/tools/make_secrets.py anbu-002   # → ~/anbu-secrets/anbu-002/secrets.h (권한 600)

컴파일할 때 --build-property "compiler.cpp.extra_flags=-I$HOME/anbu-secrets/anbu-002"로 고른다 (hardware/README.md "펌웨어 올리기").

Wi-Fi 값은 자리표시로 둔다 → 처음 켜면 설정 모드(링 보라)에서 휴대폰으로 넣는다 (H8).
"""
import getpass
import os
import pathlib
import re
import sys

dev = sys.argv[1] if len(sys.argv) > 1 else "anbu-002"
if not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", dev):
    sys.exit("기기 ID 모양이 다릅니다")
root = pathlib.Path.home() / "anbu-secrets"
out_dir = root / dev
out = out_dir / "secrets.h"
if out.exists():
    sys.exit(f"이미 있습니다: {out}  (다시 만들려면 그 파일을 지우고 실행)")

tok = getpass.getpass(f"{dev} device_token 붙여넣기 (화면에 안 보임): ").strip()
if len(tok) < 32 or not re.fullmatch(r"[\x21-\x7e]+", tok) or '"' in tok or "\\" in tok:
    sys.exit("토큰 모양이 다릅니다 (32자 이상, 공백·따옴표 없음). 다시 복사해 주세요")

out_dir.mkdir(parents=True, exist_ok=True)
os.chmod(root, 0o700)
os.chmod(out_dir, 0o700)
text = f"""// {dev} 전용. 저장소 밖에 둔다. 공유·커밋·캡처 금지.
#pragma once
const char *WIFI_SSID = "여기에_WiFi_이름";  // 그대로 두면 처음 켤 때 설정 모드(보라)
const char *WIFI_PASSWORD = "여기에_비밀번호";
const char *COLLECTOR_URL = "http://Mac_IP:8787/ingest";
const char *DEVICE_ID = "{dev}";
const char *DEVICE_TOKEN = "{tok}";
"""
fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
with os.fdopen(fd, "w", encoding="utf-8") as f:
    f.write(text)
print(f"만듦: {out} (권한 600, 토큰 {len(tok)}자)")
