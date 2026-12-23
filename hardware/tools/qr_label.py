"""안부등 QR 라벨 만들기 (컴퓨터 안에서만, 인터넷 사용 안 함).

SQL Editor의 add_device / reissue_claim_code 결과에서 `qr` 값을 복사해 둔 뒤 실행한다.
입력은 화면에 보이지 않는다. 여러 대면 계속 넣고, 끝낼 때는 빈 줄로 Enter.

    python3 hardware/tools/qr_label.py [출력 파일.html]   # 기본: ~/Desktop/anbu_qr_labels.html

출력 파일은 저장소 밖에 둔다 (등록 코드가 들어 있어 커밋하면 안 된다). 절차: software/backend/docs/B9_기기_등록_운영.md 3절.

출력 HTML을 브라우저로 열어 "실제 크기(100%)"로 인쇄한다. 인쇄 후 파일을 지운다 (등록 코드가 들어 있다).
라벨에는 QR, 기기 ID, 등록 코드만 넣는다. 기기 토큰은 절대 넣지 않는다.
"""
import getpass
import html
import os
import re
import sys

import qrcode
import qrcode.image.svg

PATTERN = re.compile(r"^anbu-light://device/([A-Za-z0-9_-]{1,32})\?c=([A-Z2-9]{16})$")


def label(qr_text: str) -> str:
    m = PATTERN.match(qr_text)
    if not m:
        raise ValueError("QR 문자열 모양이 다릅니다 (anbu-light://device/<기기 ID>?c=<등록 코드 16자>)")
    device_id, code = m.groups()
    grouped = "-".join(code[i:i + 4] for i in range(0, 16, 4))
    img = qrcode.make(qr_text, image_factory=qrcode.image.svg.SvgPathImage,
                      error_correction=qrcode.constants.ERROR_CORRECT_M, border=2)
    svg = img.to_string(encoding="unicode")
    svg = re.sub(r'width="[^"]+" height="[^"]+"', 'width="26mm" height="26mm"', svg, count=1)
    return f"""
<div class="label">
  <div class="qr">{svg}</div>
  <div class="text">
    <div class="name">안부등 <b>{html.escape(device_id)}</b></div>
    <div class="cap">등록 코드</div>
    <div class="code">{html.escape(grouped)}</div>
    <div class="hint">보호자 앱 → 기기 등록에서 QR을 찍거나 코드를 입력하세요</div>
  </div>
</div>"""


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Desktop/anbu_qr_labels.html")
    labels = []
    while True:
        text = getpass.getpass(f"QR 문자열 {len(labels) + 1} (끝내려면 빈 줄): ").strip()
        if not text:
            break
        try:
            labels.append(label(text))
            print("  추가됨")
        except ValueError as e:
            print(f"  {e}")
    if not labels:
        print("만든 라벨이 없습니다.")
        return
    page = f"""<!DOCTYPE html><html lang="ko"><head><meta charset="utf-8"><title>안부등 QR 라벨</title>
<style>
  @page {{ size: A4; margin: 12mm; }}
  body {{ font-family: -apple-system, "Apple SD Gothic Neo", sans-serif; }}
  .label {{ display: inline-flex; gap: 3mm; align-items: center; width: 80mm; height: 32mm;
           border: 0.3mm dashed #999; padding: 2mm; margin: 0 2mm 3mm 0; box-sizing: border-box; }}
  .qr svg {{ display: block; }}
  .name {{ font-size: 11pt; }}
  .cap {{ font-size: 7pt; color: #555; margin-top: 1.5mm; }}
  .code {{ font-family: Menlo, monospace; font-size: 10.5pt; font-weight: 700; letter-spacing: 0.3mm; }}
  .hint {{ font-size: 6.5pt; color: #555; margin-top: 1.5mm; line-height: 1.3; }}
</style></head><body>{''.join(labels)}</body></html>"""
    with open(out, "w", encoding="utf-8") as f:
        f.write(page)
    print(f"{len(labels)}장 → {out}  (인쇄 후 지우세요)")


if __name__ == "__main__":
    main()
