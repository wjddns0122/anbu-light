#!/usr/bin/env python3
"""기기 없이 수신 서버를 시험한다.

    DEVICE_TOKEN=<토큰> python3 send_sample.py http://127.0.0.1:8787/ingest

sample_request.json(지어낸 값)을 보내고, 같은 묶음의 재전송과 틀린 토큰도 확인한다.
device_id는 sample-000, test_mode는 true라 학습 데이터에서 걸러진다.
"""
import json
import os
import pathlib
import random
import sys
import urllib.error
import urllib.request


def post(url, token, body):
    request = urllib.request.Request(
        url,
        data=json.dumps(body).encode(),
        headers={"Content-Type": "application/json", "X-Device-Token": token},
    )
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, response.read().decode()
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode()


def main():
    token = os.environ.get("DEVICE_TOKEN")
    if len(sys.argv) != 2 or not token:
        sys.exit(__doc__)
    url = sys.argv[1]
    body = json.loads((pathlib.Path(__file__).resolve().parent / "sample_request.json").read_text(encoding="utf-8"))
    body["boot_id"] = random.randrange(2**31)  # 실행할 때마다 새 부팅으로 본다

    count = len(body["records"])
    checks = [
        ("처음 전송: 200", token, 200, {"saved": count, "duplicated": 0}),
        ("같은 묶음 재전송: 200, 새로 저장 0", token, 200, {"saved": 0, "duplicated": count}),
        ("틀린 토큰: 401", token + "x", 401, None),
    ]
    failed = 0
    for name, used, want_code, want_body in checks:
        code, text = post(url, used, body)
        ok = code == want_code
        print(f"{'OK  ' if ok else 'FAIL'} {name} -> {code} {text}")
        failed += not ok
        if want_body is not None:
            try:
                same = json.loads(text) == want_body
            except ValueError:
                same = False
            if not same:
                print(f"     참고: 참고 수신기의 본문은 {want_body}. 기기는 본문을 읽지 않는다.")

    body["boot_id"] = random.randrange(2**31)
    body["records"] = [dict(body["records"][1], seq=i) for i in range(1, 61)]
    code, text = post(url, token, body)
    print(f"{'OK  ' if code == 200 else 'FAIL'} 최대 60개 묶음: 200 -> {code} {text}")
    failed += code != 200
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
