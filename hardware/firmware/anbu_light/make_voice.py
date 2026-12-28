#!/usr/bin/env python3
"""음성 안내를 voice.h로 만든다. 프로젝트 어디서 실행해도 된다.

    python3 hardware/firmware/anbu_light/make_voice.py

voice_src/<이름>.m4a (또는 wav, mp3)가 있으면 그 녹음을 쓰고,
없으면 Mac 기본 한국어 음성(say)으로 임시 음성을 만든다. ffmpeg가 필요하다.
"""
import array
import pathlib
import subprocess
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
RATE = 16000
CLIPS = {
    "check": "괜찮으시면 버튼을 눌러 주세요.",
    "ok": "확인됐어요. 고맙습니다.",
    "alert": "알림을 보냈어요.",
    "sending": "보호자에게 알리는 중이에요. 잠시만 기다려 주세요.",
    "fail": "알림을 보내지 못했어요. 급하시면 119에 전화하세요.",
    "hot": "실내가 더워요. 물을 드시고 시원하게 해 주세요.",
    "cold": "실내가 추워요. 따뜻하게 해 주세요.",
}


def load(name, text, tmp):
    recorded = [p for p in (HERE / "voice_src" / f"{name}.{e}" for e in ("m4a", "wav", "mp3")) if p.exists()]
    if recorded:
        source = recorded[0]
    else:
        source = pathlib.Path(tmp) / f"{name}.aiff"
        subprocess.run(["say", "-v", "Yuna", "-o", str(source), text], check=True)
    raw = subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-i", str(source), "-ac", "1", "-ar", str(RATE), "-f", "s16le", "-"],
        check=True, capture_output=True,
    ).stdout
    samples = array.array("h", raw)
    peak = max((abs(s) for s in samples), default=0)
    if peak < 100:
        raise SystemExit(f"{name}: 소리가 없다. 녹음 파일이나 say 음성을 확인한다.")
    # 크기를 맞춰 둔다. 실제 음량은 펌웨어의 VOICE_PEAK가 정한다.
    return array.array("h", (int(s * 32000 / peak) for s in samples)), bool(recorded)


def main():
    out = ["// make_voice.py가 만든 파일. 직접 고치지 않는다.", "#pragma once", "#include <Arduino.h>", ""]
    total = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, text in CLIPS.items():
            samples, recorded = load(name, text, tmp)
            total += len(samples) * 2
            print(f"{name}: {len(samples) / RATE:.1f}초 ({'녹음' if recorded else '임시 음성'})")
            out.append(f"const int16_t VOICE_{name.upper()}[] PROGMEM = {{")
            out += [",".join(map(str, samples[i:i + 16])) + "," for i in range(0, len(samples), 16)]
            out.append("};")
            out.append(f"const size_t VOICE_{name.upper()}_LEN = {len(samples)};")
            out.append("")
    (HERE / "voice.h").write_text("\n".join(out), encoding="utf-8")
    print(f"voice.h 생성, 음성 {total // 1024} KB")


if __name__ == "__main__":
    main()
