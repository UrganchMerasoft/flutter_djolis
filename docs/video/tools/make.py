"""Djolis aksiyalari - video yig'uvchi (flutter_djolis_men/docs/video/tools dan).

    python3 make.py speak promo uz      ElevenLabs'dan diktor qatorlari (limit sarflanadi)
    python3 make.py preview promo uz    diktorsiz video: kadrlar va vaqtni tekshirish
    python3 make.py build promo uz      musiqa + diktor + kadrlar -> mp4

Kalit `~/.elevenlabs_key` yoki `ELEVENLABS_API_KEY` dan olinadi, chatga
tushmaydi. Sahna uzunligi diktorning HAQIQIY ovoz uzunligidan hisoblanadi:
matn o'zgarsa vaqtni qo'lda surish shart emas.

Kadrlar diskka yozilmaydi: to'g'ridan-to'g'ri ffmpeg'ga uzatiladi.
"""
import json
import math
import os
import subprocess
import sys
import urllib.error
import urllib.request
import wave

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import common as C  # noqa: E402
from common import F, W, H, FPS  # noqa: E402
from narration import MODEL, VIDEOS, VOICES  # noqa: E402

VIDEO_DIR = os.path.dirname(HERE)
SR = 44100
API = "https://api.elevenlabs.io/v1"

LEAD = 0.75   # sahna boshidan diktorgacha
TAIL = 1.0    # diktordan keyin sahna yana shuncha turadi
XF = 0.45     # sahnalar orasidagi o'tish
MIN_DUR = {"intro": 4.6, "outro": 5.2, "step": 3.2}


# ------------------------------------------------------------------- diktor
def api_key():
    k = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    if k:
        return k
    p = os.path.expanduser("~/.elevenlabs_key")
    if os.path.exists(p):
        return open(p).read().strip()
    sys.exit("Kalit topilmadi: ~/.elevenlabs_key yoki ELEVENLABS_API_KEY.")


def voice_dir(video, lang):
    return os.path.join(VIDEO_DIR, "voice", f"{video}-{lang}")


def read_wav(path):
    """wav -> (n, 2) float."""
    w = wave.open(path)
    a = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float64) / 32768.0
    return np.stack([a, a], axis=1) if w.getnchannels() == 1 else a.reshape(-1, 2)


def speak(video, lang, only=None):
    out = voice_dir(video, lang)
    os.makedirs(out, exist_ok=True)
    key = api_key()
    print(f"model: {MODEL} | ovoz: {VOICES[lang]}")
    for i, sc in enumerate(VIDEOS[video]):
        if only and i not in only:
            continue
        body = {"text": sc["say"][lang], "model_id": MODEL, "language_code": lang,
                "voice_settings": {"stability": 0.5, "similarity_boost": 0.75,
                                   "use_speaker_boost": True}}
        r = urllib.request.Request(
            f"{API}/text-to-speech/{VOICES[lang]}?output_format=mp3_44100_128",
            data=json.dumps(body).encode(),
            headers={"xi-api-key": key, "Content-Type": "application/json"})
        try:
            raw = urllib.request.urlopen(r, timeout=120).read()
        except urllib.error.HTTPError as e:
            sys.exit(f"{i}: xato {e.code} {e.read()[:300].decode('utf8', 'replace')}")
        mp3 = os.path.join(out, f"line{i:02d}.mp3")
        open(mp3, "wb").write(raw)
        wav = os.path.join(out, f"line{i:02d}.wav")
        # boshidagi va oxiridagi sukunat kesiladi: vaqtni haqiqiy nutq belgilaydi
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", mp3,
                        "-af", "silenceremove=start_periods=1:start_threshold=-45dB,"
                               "areverse,silenceremove=start_periods=1:start_threshold=-45dB,areverse",
                        "-ar", str(SR), "-ac", "2", wav], check=True)
        print(f"{i:2d}: {len(read_wav(wav)) / SR:4.1f}s  {sc['say'][lang]}")


def voice_lengths(video, lang, estimate=False):
    out = []
    for i, sc in enumerate(VIDEOS[video]):
        p = os.path.join(voice_dir(video, lang), f"line{i:02d}.wav")
        if os.path.exists(p) and not estimate:
            out.append(len(read_wav(p)) / SR)
        elif estimate:
            out.append(len(sc["say"][lang]) / 14.5)  # taxminan 14.5 belgi/s
        else:
            sys.exit(f"{p} yo'q - avval: python3 make.py speak {video} {lang}")
    return out


def timeline(video, lang, estimate=False):
    """(sahna uzunliklari, boshlanishlari, umumiy uzunlik)."""
    durs = []
    for sc, v in zip(VIDEOS[video], voice_lengths(video, lang, estimate)):
        durs.append(max(MIN_DUR[sc.get("kind", "step")], LEAD + v + TAIL))
    starts, acc = [], 0.0
    for d in durs:
        starts.append(acc)
        acc += d - XF
    return durs, starts, acc + XF


# -------------------------------------------------------------------- kadrlar
_DEV = {}


def device(video, shot):
    key = (video, shot)
    if key not in _DEV:
        _DEV[key] = C.Device(os.path.join(C.SHOTS, video, shot))
    return _DEV[key]


_LOGO = Image.open(os.path.join(C.ROOT, "assets", "images", "djolis_logo.png")).convert("RGBA")


def logo(layer, t, y, size=300):
    p = C.ease_out(C.seg(t, 0.1, 0.8))
    if p <= 0:
        return
    w = int(size * C.lerp(0.7, 1.0, p))
    h = int(w * _LOGO.height / _LOGO.width)
    img = _LOGO.resize((w, h), Image.LANCZOS)
    layer.alpha_composite(C.with_alpha(img, p), (W // 2 - w // 2, y - h // 2))


def draw_scene(layer, video, lang, idx, t, step_no, steps_total):
    sc = VIDEOS[video][idx]
    kind = sc.get("kind", "step")
    C.scene_bg(layer, t, gy=0.3 if kind == "step" else 0.4)

    if kind in ("intro", "outro"):
        logo(layer, t, 620 if kind == "intro" else 560)
        lines = sc["title"][lang]
        font = F["bold"](96 if kind == "intro" else 72)
        y = C.kinetic_lines(layer, lines, 800, font, C.WHITE + (255,), t, start=0.45, gap=10)
        p = C.ease_out(C.seg(t, 1.2, 0.6))
        if p > 0:
            chip = C.pill(sc["chip"][lang], F["med"](44), C.BG0, C.GOLD + (255,), pad_x=44, pad_y=20)
            layer.alpha_composite(C.with_alpha(chip, p), (W // 2 - chip.width // 2, y + 50))
        return

    prev = VIDEOS[video][idx - 1] if idx > 0 else {}
    same_shot = prev.get("shot") == sc["shot"]
    dev = device(video, sc["shot"])
    C.step_badge(layer, step_no, steps_total, t)
    dev.draw(layer, t, start=-1.0 if same_shot else 0.25)
    if sc.get("box"):
        C.spotlight(layer, dev, sc["box"], t, start=0.55 if same_shot else 0.85,
                    tap=sc.get("tap", True))
    C.caption(layer, sc["head"][lang], sc["sub"][lang], t, 0.45)


def render(video, lang, durs, starts, total, out_path):
    scenes = VIDEOS[video]
    steps = [i for i, s in enumerate(scenes) if s.get("kind", "step") == "step"]
    step_no = {i: n + 1 for n, i in enumerate(steps)}
    n = int(total * FPS)
    ff = subprocess.Popen(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
         "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-",
         "-c:v", "libx264", "-preset", "medium", "-crf", "19", "-pix_fmt", "yuv420p",
         out_path], stdin=subprocess.PIPE)
    print(f"sahnalar: {len(scenes)}, davomiylik: {total:.1f}s, kadrlar: {n}")
    for f in range(n):
        t = f / FPS
        frame = Image.new("RGBA", (W, H), C.BG0 + (255,))
        for si, (st, d) in enumerate(zip(starts, durs)):
            if t < st - 1e-3 or t > st + d:
                continue
            lt = t - st
            layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
            draw_scene(layer, video, lang, si, lt, step_no.get(si, 0), len(steps))
            a = 1.0
            if lt < XF and si > 0:
                a = C.ease_in_out(lt / XF)
            if lt > d - XF and si < len(scenes) - 1:
                a = min(a, C.ease_in_out((d - lt) / XF))
            frame.alpha_composite(C.with_alpha(layer, a))
        ff.stdin.write(frame.convert("RGB").tobytes())
        if f % 300 == 0:
            print(f"  {f}/{n}")
    ff.stdin.close()
    if ff.wait() != 0:
        sys.exit("ffmpeg kadrlarni yig'a olmadi")


# --------------------------------------------------------------------- musiqa
def _add(buf, x, at, gain=1.0, pan=0.5):
    i = int(at * SR)
    if i < 0 or i >= len(buf):
        return
    k = min(len(x), len(buf) - i)
    buf[i:i + k, 0] += x[:k] * gain * math.sqrt(1 - pan)
    buf[i:i + k, 1] += x[:k] * gain * math.sqrt(pan)


def _pad(freq, dur):
    t = np.arange(int(dur * SR)) / SR
    w = np.sin(2 * np.pi * freq * t) + 0.22 * np.sin(4 * np.pi * freq * t) + 0.07 * np.sin(6 * np.pi * freq * t)
    return w * np.clip(t / (dur * 0.38), 0, 1) ** 1.6 * np.clip((dur - t) / (dur * 0.34), 0, 1) ** 1.15


def _pluck(freq, dur, decay=4.0, bright=0.35):
    t = np.arange(int(dur * SR)) / SR
    return (np.sin(2 * np.pi * freq * t) + bright * np.sin(4 * np.pi * freq * t)) * np.exp(-t * decay)


def music(total, starts):
    """Sokin fon: ko'tarilib so'nadigan akkordlar, yengil arpejio, o'tishlarda shitirlash.

    `flutter_urg_sagban/docs/video/tools/audio.py` dagi uslub, bayram qismisiz.
    """
    beat = 60.0 / 70.0
    bar = beat * 4
    prog = [[261.63, 329.63, 392.00], [220.00, 261.63, 329.63],
            [174.61, 220.00, 261.63], [196.00, 246.94, 293.66]]
    roots = [130.81, 110.00, 87.31, 98.00]
    n = int((total + 1.0) * SR)
    buf = np.zeros((n, 2))
    rng = np.random.default_rng(3)

    for b in range(int(total / bar) + 2):
        at = b * bar
        for j, f in enumerate(prog[b % 4]):
            _add(buf, _pad(f, bar * 1.16), at, 0.06, min(max(0.5 + (j - 1) * 0.17, 0.08), 0.92))
        _add(buf, _pluck(roots[b % 4], 1.5, 2.6, 0.12), at, 0.09)

    at, k = 0.0, 0
    while at < total - 0.6:
        f = prog[int(at / bar) % 4][[0, 2, 1, 2][k % 4]] * 2
        if k % 8 != 7:
            _add(buf, _pluck(f, 0.8, 7.0, 0.3), at, 0.035, 0.36 if k % 2 == 0 else 0.64)
        at += beat / 2
        k += 1

    for st in starts[1:]:
        ln = int(0.5 * SR)
        nz = np.convolve(rng.standard_normal(ln), np.ones(18) / 18, mode="same")
        e = np.concatenate([np.linspace(0, 1, int(ln * 0.4)), np.exp(-np.linspace(0, 5, ln - int(ln * 0.4)))])
        _add(buf, nz * e, max(0.0, st - 0.2), 0.12)

    out = buf.copy()
    for delay, g in ((0.037, 0.2), (0.059, 0.15), (0.089, 0.1), (0.131, 0.06)):
        d = int(delay * SR)
        out[d:] += buf[:-d] * g
    end = int(total * SR)
    out = out[:end]
    out[:int(0.15 * SR)] *= np.linspace(0, 1, int(0.15 * SR))[:, None]
    fo = int(2.2 * SR)
    out[-fo:] *= np.linspace(1, 0, fo)[:, None]
    return out / max(np.abs(out).max(), 1e-9) * 0.8


def mix_audio(video, lang, durs, starts, total, with_voice=True):
    bed = music(total, starts)
    n = len(bed)
    voice = np.zeros((n, 2))
    duck = np.ones(n)
    if with_voice:
        for i, st in enumerate(starts):
            v = read_wav(os.path.join(voice_dir(video, lang), f"line{i:02d}.wav"))
            v = v * (0.9 / max(np.abs(v).max(), 1e-9))
            s0 = int((st + LEAD) * SR)
            k = min(len(v), n - s0)
            voice[s0:s0 + k] += v[:k]
            fade = int(0.3 * SR)
            a0, a1 = max(0, s0 - fade), min(n, s0 + k + fade)
            seg = np.full(a1 - a0, 0.22)
            seg[:fade] = np.linspace(1, 0.22, fade)
            seg[-fade:] = np.linspace(0.22, 1, fade)
            duck[a0:a1] = np.minimum(duck[a0:a1], seg)
    out = bed * duck[:, None] * 0.55 + voice
    pk = np.abs(out).max()
    if pk > 0.95:
        out = out / pk * 0.95
    return out


def write_wav(path, data):
    with wave.open(path, "w") as f:
        f.setnchannels(2)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes((np.clip(data, -1, 1) * 32767).astype(np.int16).tobytes())


# ----------------------------------------------------------------------- yig'ish
def build(video, lang, with_voice=True):
    durs, starts, total = timeline(video, lang, estimate=not with_voice)
    work = os.path.join(VIDEO_DIR, "build")
    os.makedirs(work, exist_ok=True)
    silent = os.path.join(work, f"{video}-{lang}-silent.mp4")
    wav = os.path.join(work, f"{video}-{lang}.wav")
    render(video, lang, durs, starts, total, silent)
    write_wav(wav, mix_audio(video, lang, durs, starts, total, with_voice))
    name = f"djolis-{video}-{lang}" + ("" if with_voice else "-preview") + ".mp4"
    out = os.path.join(VIDEO_DIR, name)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", silent, "-i", wav,
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest",
                    "-movflags", "+faststart", out], check=True)
    print("video:", out, f"({total:.1f}s)")


if __name__ == "__main__":
    cmd, video, lang = sys.argv[1], sys.argv[2], sys.argv[3]
    if cmd == "speak":
        speak(video, lang, {int(a) for a in sys.argv[4:]} or None)
    elif cmd == "preview":
        build(video, lang, with_voice=False)
    elif cmd == "build":
        build(video, lang, with_voice=True)
    else:
        sys.exit(__doc__)
