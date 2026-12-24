"""안부등 로고(집 + 빛)로 Android 7 이하용 ic_launcher.png를 만든다.

Android 8 이상은 res/mipmap-anydpi-v26/ic_launcher.xml(벡터)을 쓴다. 그림은 assets/brand/logo.svg와 같다.
Pillow가 필요하다. software/frontend/app에서:
    python3 tool/make_launcher_icons.py android/app/src/main/res
"""
import math
import sys
from PIL import Image, ImageDraw

TEAL = (20, 184, 166)
AMBER = (251, 191, 36)
WHITE = (255, 255, 255)


def blend(top, bottom, a):
    return tuple(round(t * a + b * (1 - a)) for t, b in zip(top, bottom))


def arc(cx, cy, r, a0, a1, n=40):
    return [(cx + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + r * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]


ROOF = [(9, 30), (32, 11), (55, 30)]
BODY = [(16, 27), (16, 49)] + arc(21, 49, 5, 180, 90) + [(43, 54)] + arc(43, 49, 5, 90, 0) + [(48, 27)]


def stroke(draw, pts, width, color, tf):
    r = width / 2
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        steps = max(1, int(math.hypot(x1 - x0, y1 - y0) * 8))
        for i in range(steps + 1):
            x = x0 + (x1 - x0) * i / steps
            y = y0 + (y1 - y0) * i / steps
            cx, cy = tf(x, y)
            rr = r * tf.scale
            draw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=color)


def circle(draw, cx, cy, r, color, tf):
    x, y = tf(cx, cy)
    rr = r * tf.scale
    draw.ellipse([x - rr, y - rr, x + rr, y + rr], fill=color)


class Tf:
    def __init__(self, scale, ox, oy):
        self.scale, self.ox, self.oy = scale, ox, oy

    def __call__(self, x, y):
        return self.ox + x * self.scale, self.oy + y * self.scale


def icon(size, ss=8):
    big = size * ss
    img = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    inset = big * 2 / 48
    side = big - 2 * inset
    d.rounded_rectangle([inset, inset, inset + side, inset + side], radius=side * 0.27, fill=TEAL)
    # A1 로고 상자처럼 52 상자 안에 36 로고 (0.69)
    sym = side * 36 / 52
    tf = Tf(sym / 64, inset + (side - sym) / 2, inset + (side - sym) / 2)
    circle(d, 32, 38, 13, blend(AMBER, TEAL, 0.28), tf)
    stroke(d, ROOF, 5, WHITE, tf)
    stroke(d, BODY, 5, WHITE, tf)
    circle(d, 32, 38, 7, AMBER, tf)
    return img.resize((size, size), Image.LANCZOS)


res = sys.argv[1]
for folder, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    icon(size).save(f'{res}/mipmap-{folder}/ic_launcher.png', optimize=True)
if len(sys.argv) > 2:
    icon(512).save(sys.argv[2])
