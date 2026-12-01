#!/usr/bin/env python3
"""안부등 원본 데이터를 같은 Wi-Fi의 Mac에서 받아 파일로 저장한다.

    python3 hardware/collector/receive.py

- 주소: POST http://<Mac IP>:8787/ingest, 헤더 X-Device-Token
- 토큰은 환경 변수 DEVICE_TOKEN, 없으면 firmware/anbu_light/secrets.h의 DEVICE_TOKEN을 읽는다.
- 저장: collector/data/<기기>-<받은 날짜>.jsonl (한 줄에 기록 하나)
- 형식은 hardware/데이터_약속.md를 따른다.
- 암호화하지 않는 HTTP다. 믿을 수 있는 집 Wi-Fi에서 시험할 때만 쓴다.
"""
import argparse
import datetime as dt
import hmac
import json
import os
import pathlib
import re
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Lock

HERE = pathlib.Path(__file__).resolve().parent
SECRETS = HERE.parent / "firmware" / "anbu_light" / "secrets.h"
MAX_BODY = 64 * 1024
DEVICE_ID = re.compile(r"[A-Za-z0-9_-]{1,32}")


def read_token():
    if os.environ.get("DEVICE_TOKEN"):  # secrets.h 없이 시험할 때
        return os.environ["DEVICE_TOKEN"]
    match = re.search(r'DEVICE_TOKEN\s*=\s*"([^"]+)"', SECRETS.read_text(encoding="utf-8"))
    if not match:
        sys.exit(f"{SECRETS}에 DEVICE_TOKEN이 없다.")
    return match.group(1)


class Store:
    def __init__(self, folder):
        self.folder = pathlib.Path(folder)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.lock = Lock()
        self.seen = set()
        for path in self.folder.glob("*.jsonl"):
            for line in path.read_text(encoding="utf-8").splitlines():
                try:
                    row = json.loads(line)
                    self.seen.add((row["device_id"], row["boot_id"], row["seq"]))
                except (ValueError, KeyError):
                    continue  # 쓰다가 끊긴 줄은 건너뛴다

    def save(self, body):
        device, boot = body["device_id"], body["boot_id"]
        if not isinstance(device, str) or not DEVICE_ID.fullmatch(device) or type(boot) is not int:
            raise ValueError("device_id 또는 boot_id")
        records = body["records"]
        if not isinstance(records, list) or not all(
            isinstance(r, dict) and type(r.get("seq")) is int and isinstance(r.get("type"), str) for r in records
        ):
            raise ValueError("records")
        now = dt.datetime.now().astimezone()
        with self.lock:
            fresh, keys = [], []
            for record in records:
                key = (device, boot, record["seq"])
                if key in self.seen or key in keys:
                    continue
                keys.append(key)
                fresh.append({
                    **record,
                    "device_id": device,
                    "boot_id": boot,
                    "test_mode": bool(body.get("test_mode")),
                    "fw": body.get("fw"),
                    "received_at": now.isoformat(timespec="milliseconds"),
                })
            if fresh:
                with open(self.folder / f"{device}-{now:%Y%m%d}.jsonl", "a", encoding="utf-8") as f:
                    f.writelines(json.dumps(r, ensure_ascii=False) + "\n" for r in fresh)
                self.seen.update(keys)
        return len(fresh), len(records) - len(fresh)


def make_handler(store, token):
    class Handler(BaseHTTPRequestHandler):
        timeout = 10

        def reply(self, code, data):
            payload = json.dumps(data).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

        def do_POST(self):
            if self.path != "/ingest":
                return self.reply(404, {"error": "not found"})
            given = self.headers.get("X-Device-Token", "")
            if not hmac.compare_digest(given.encode(), token.encode()):
                return self.reply(401, {"error": "token"})
            try:
                length = int(self.headers.get("Content-Length", "0"))
                if not 0 < length <= MAX_BODY:
                    return self.reply(413, {"error": "size"})
                body = json.loads(self.rfile.read(length))
                saved, duplicated = store.save(body)
            except (ValueError, KeyError, TypeError) as error:
                return self.reply(400, {"error": str(error)})
            print(f"{dt.datetime.now():%H:%M:%S} {body['device_id']} 저장 {saved}, 중복 {duplicated}, "
                  f"버림 {body.get('dropped', 0)}", flush=True)
            self.reply(200, {"saved": saved, "duplicated": duplicated})

        def log_message(self, *args):
            pass

    return Handler


def main():
    parser = argparse.ArgumentParser(description="안부등 원본 데이터 수신")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--data", default=str(HERE / "data"))
    args = parser.parse_args()
    server = ThreadingHTTPServer(("0.0.0.0", args.port), make_handler(Store(args.data), read_token()))
    print(f"수신 대기: 포트 {args.port}, 저장 폴더 {args.data}. 끝낼 때 Ctrl+C", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
