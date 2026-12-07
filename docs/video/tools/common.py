"""Chizish yordamchilari: fon, telefon ramkasi, belgilash ramkasi, izohlar.

Uslub `flutter_urg_sagban/docs/video/tools/render.py` dan olingan (qora fon,
telefon ramkasi + spotlight + izoh), lekin rang Djolis'niki: oltin.
1080x1920, 30 fps.
"""
import math
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
SHOTS = os.path.join(os.path.dirname(HERE), "shots")
FONTS = os.path.join(ROOT, "assets", "fonts")

W, H = 1080, 1920
FPS = 30

BG0 = (8, 9, 12)
BG1 = (24, 22, 20)
GOLD = (245, 183, 40)
GOLD_SOFT = (250, 208, 110)
WHITE = (255, 255, 255)
MUTED = (160, 164, 172)

F = {}
for _name, _file in (("light", "Inter-Light"), ("reg", "Inter-Regular"),
                     ("med", "Inter-Medium"), ("bold", "Inter-Bold")):
    F[_name] = (lambda size, _f=os.path.join(FONTS, f"{_file}.ttf"):
                ImageFont.truetype(_f, size))


def ease_out(t):
    return 1 - (1 - t) ** 3


def ease_in_out(t):
    t = clamp01(t)
    return t * t * (3 - 2 * t)


def clamp01(t):
    return max(0.0, min(1.0, t))


def seg(t, start, dur):
    """[start, start+dur] oralig'ida 0 -> 1."""
    return clamp01((t - start) / dur) if dur > 0 else float(t >= start)


def lerp(a, b, t):
    return a + (b - a) * t


def with_alpha(img, a):
    if a >= 1:
        return img
    out = img.copy()
    alpha = out.getchannel("A").point(lambda v: int(v * max(0.0, a)))
    out.putalpha(alpha)
    return out


def text_w(d, s, font):
    l, _, r, _ = d.textbbox((0, 0), s, font=font)
    return r - l


def wrap(s, font, max_w):
    """Matnni [max_w] kenglikka sig'adigan qatorlarga bo'ladi."""
    d = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    words, lines, cur = s.split(), [], ""
    for w in words:
        nxt = f"{cur} {w}".strip()
        if text_w(d, nxt, font) <= max_w or not cur:
            cur = nxt
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


# --------------------------------------------------------------- tayyor qatlam
def _make_bg():
    base = Image.new("RGB", (W, H), BG0)
    d = ImageDraw.Draw(base)
    for y in range(H):
        t = (y / H) ** 0.7
        d.line([(0, y), (W, y)], fill=tuple(int(lerp(BG1[i], BG0[i], t)) for i in range(3)))
    return base.convert("RGBA")


def _make_glow(radius, color, strength):
    size = radius * 2
    g = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(g)
    for i in range(radius, 0, -6):
        a = int(strength * (i / radius) ** 2.2)
        d.ellipse([radius - i, radius - i, radius + i, radius + i], fill=color + (a // 8,))
    return g.filter(ImageFilter.GaussianBlur(radius * 0.22))


BG = _make_bg()
GLOW = _make_glow(520, GOLD, 120)


def make_device(path, target_h):
    """Skrinshotni yumaloq burchak, ramka va soya bilan o'raydi."""
    im = Image.open(path).convert("RGBA")
    w = int(im.width * target_h / im.height)
    im = im.resize((w, target_h), Image.LANCZOS)

    r = int(w * 0.11)
    mask = Image.new("L", (w, target_h), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w - 1, target_h - 1], r, fill=255)
    im.putalpha(mask)

    pad = 90
    canvas = Image.new("RGBA", (w + pad * 2, target_h + pad * 2), (0, 0, 0, 0))
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [pad, pad + 14, pad + w, pad + target_h + 14], r, fill=(0, 0, 0, 190))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(34)))

    ring = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    ImageDraw.Draw(ring).rounded_rectangle(
        [pad - 9, pad - 9, pad + w + 8, pad + target_h + 8], r + 9,
        outline=(40, 40, 44, 255), width=10)
    ImageDraw.Draw(ring).rounded_rectangle(
        [pad - 11, pad - 11, pad + w + 10, pad + target_h + 10], r + 11,
        outline=(255, 255, 255, 40), width=2)
    canvas.alpha_composite(ring)
    canvas.alpha_composite(im, (pad, pad))
    return canvas, pad


def pill(text, font, fg, bg, pad_x=30, pad_y=16):
    tmp = ImageDraw.Draw(Image.new("RGBA", (10, 10)))
    w = int(text_w(tmp, text, font) + pad_x * 2)
    h = int(font.size + pad_y * 2)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, w - 1, h - 1], h // 2, fill=bg)
    d.text((w / 2, h / 2), text, font=font, fill=fg, anchor="mm")
    return img


# ------------------------------------------------------------------ sahna qismi
def scene_bg(layer, t, gx=0.5, gy=0.32):
    layer.alpha_composite(BG, (0, 0))
    x = int(W * gx - GLOW.width / 2 + math.sin(t * 0.35) * 40)
    y = int(H * gy - GLOW.height / 2 + math.cos(t * 0.28) * 30)
    layer.alpha_composite(GLOW, (x, y))


def kinetic_lines(layer, lines, y0, font, fill, t, start=0.0, step=0.16, gap=14):
    """Qatorlar ketma-ket pastdan suzib chiqadi."""
    y = y0
    for i, s in enumerate(lines):
        p = ease_out(seg(t, start + i * step, 0.55))
        if p > 0:
            tmp = Image.new("RGBA", (W, font.size + 40), (0, 0, 0, 0))
            ImageDraw.Draw(tmp).text((W // 2, 20), s, font=font, fill=fill, anchor="ma")
            layer.alpha_composite(with_alpha(tmp, p), (0, y - 20 + int((1 - p) * 42)))
        y += font.size + gap
    return y


class Device:
    """Ekrandagi telefon: joylashuvi va ichidagi nuqtani sahnaga o'girish."""

    H = 1250
    TOP = 320

    def __init__(self, path):
        self.img, self.pad = make_device(path, self.H)
        self.w = self.img.width - self.pad * 2
        self.x0 = W // 2 - self.w // 2

    def draw(self, layer, t, start=0.0, alpha=1.0):
        p = ease_out(seg(t, start, 0.6)) * alpha
        if p <= 0:
            return
        sc = lerp(1.05, 1.0, ease_out(seg(t, start, 0.6)))
        img = self.img
        if sc != 1.0:
            img = img.resize((int(img.width * sc), int(img.height * sc)), Image.BILINEAR)
        dy = int((1 - ease_out(seg(t, start, 0.6))) * 60)
        layer.alpha_composite(with_alpha(img, p),
                              (int(W / 2 - img.width / 2), self.TOP - self.pad + dy))

    def box(self, frac):
        """Skrinshotdagi ulush (x0, y0, x1, y1) -> sahnadagi piksellar."""
        fx0, fy0, fx1, fy1 = frac
        return (self.x0 + fx0 * self.w, self.TOP + fy0 * self.H,
                self.x0 + fx1 * self.w, self.TOP + fy1 * self.H)


def spotlight(layer, dev, frac, t, start, tap=True):
    """Bosiladigan joy: atrofi qorayadi, oltin ramka urib turadi, barmoq bosadi."""
    p = ease_out(seg(t, start, 0.5))
    if p <= 0:
        return
    x0, y0, x1, y1 = dev.box(frac)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    k = lerp(1.3, 1.0, p)
    hw, hh = (x1 - x0) / 2 * k + 10, (y1 - y0) / 2 * k + 10
    r = min(26, hh)

    # telefonning qolgan qismi xiralashadi - ko'z faqat shu joyga tushadi
    dim = Image.new("RGBA", (W, H), (0, 0, 0, int(120 * p)))
    hole = Image.new("L", (W, H), 255)
    ImageDraw.Draw(hole).rounded_rectangle([cx - hw, cy - hh, cx + hw, cy + hh], r, fill=0)
    dev_mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(dev_mask).rounded_rectangle(
        [dev.x0, dev.TOP, dev.x0 + dev.w, dev.TOP + dev.H], int(dev.w * 0.11), fill=255)
    from PIL import ImageChops
    dim.putalpha(ImageChops.multiply(ImageChops.multiply(dim.getchannel("A"), hole), dev_mask))
    layer.alpha_composite(dim)

    # yorug'lik faqat ramka atrofidagi bo'lakda chiziladi - butun kadrni
    # har safar xiralashtirish sekin
    m = 48
    gx0, gy0 = int(cx - hw - m), int(cy - hh - m)
    glow = Image.new("RGBA", (int(hw * 2 + m * 2), int(hh * 2 + m * 2)), (0, 0, 0, 0))
    ImageDraw.Draw(glow).rounded_rectangle(
        [m - 6, m - 6, m + hw * 2 + 6, m + hh * 2 + 6], r + 6,
        outline=GOLD + (int(170 * p),), width=12)
    layer.alpha_composite(glow.filter(ImageFilter.GaussianBlur(12)), (gx0, gy0))
    pulse = 0.75 + 0.25 * math.sin((t - start) * 4.2)
    ImageDraw.Draw(layer).rounded_rectangle(
        [cx - hw, cy - hh, cx + hw, cy + hh], r,
        outline=GOLD + (int(255 * p * pulse),), width=6)

    if tap:
        # barmoq bosishi: har 1.6 s da tarqaladigan halqa. Nuqta kichik va
        # shaffof - ostidagi tugma yozuvi o'qilib tursin.
        lt = t - start - 0.9
        if lt > 0:
            ph = (lt % 1.6) / 1.6
            ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            d = ImageDraw.Draw(ov)
            rr = lerp(14, 64, ease_out(ph))
            d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr],
                      outline=WHITE + (int(220 * (1 - ph)),), width=5)
            press = math.sin(math.pi * min(1.0, ph * 3.0))
            dot = 16 - 4 * press
            d.ellipse([cx - dot, cy - dot, cx + dot, cy + dot],
                      fill=WHITE + (int(110 + 60 * press),))
            layer.alpha_composite(ov)


def caption(layer, head, sub, t, start):
    """Telefon ostidagi izoh: oltin sarlavha va kulrang tushuntirish."""
    p = ease_out(seg(t, start, 0.55))
    if p <= 0:
        return
    tmp = Image.new("RGBA", (W, 330), (0, 0, 0, 0))
    td = ImageDraw.Draw(tmp)
    y = 0
    for line in wrap(head, F["bold"](52), 980):
        td.text((W // 2, y), line, font=F["bold"](52), fill=GOLD_SOFT + (255,), anchor="ma")
        y += 66
    y += 8
    for line in wrap(sub, F["reg"](38), 960) if sub else []:
        td.text((W // 2, y), line, font=F["reg"](38), fill=MUTED + (255,), anchor="ma")
        y += 50
    layer.alpha_composite(with_alpha(tmp, p), (0, 1625 + int((1 - p) * 20)))


def step_badge(layer, n, total, t, y=170):
    """Tepadagi «2 / 7» belgisi."""
    p = ease_out(seg(t, 0.05, 0.5))
    if p <= 0:
        return
    chip = pill(f"{n} / {total}", F["bold"](44), BG0, GOLD + (255,), pad_x=38, pad_y=16)
    layer.alpha_composite(with_alpha(chip, p), (W // 2 - chip.width // 2, y))


def title(layer, text, t):
    kinetic_lines(layer, [text], 220, F["bold"](58), WHITE + (255,), t, start=0.1)
