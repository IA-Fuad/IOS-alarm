#!/usr/bin/env python3
"""Generates the app's original alarm tones (WAV, < 30 s as iOS requires for
notification sounds) and the app icon. Run from the repository root:

    python3 tools/generate_assets.py
"""
import math
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
SOUNDS = ROOT / "IOSAlarm" / "Sounds"
ICON = ROOT / "IOSAlarm" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
RATE = 22050
LENGTH = 25.0  # seconds; notification sounds must be shorter than 30 s


def tone(freq, dur, decay=4.0, harmonics=((1, 1.0),)):
    t = np.arange(int(RATE * dur)) / RATE
    sig = sum(a * np.sin(2 * math.pi * freq * h * t) for h, a in harmonics)
    env = np.exp(-decay * t) * np.minimum(1, t * 200)  # soft attack, exp decay
    return sig * env


def place(buf, clip, start):
    i = int(start * RATE)
    end = min(len(buf), i + len(clip))
    buf[i:end] += clip[: end - i]


def render(pattern, period):
    buf = np.zeros(int(RATE * LENGTH))
    t = 0.0
    while t < LENGTH:
        for offset, clip in pattern:
            place(buf, clip, t + offset)
        t += period
    buf /= np.max(np.abs(buf)) or 1
    return buf * 0.85


def write(name, buf):
    SOUNDS.mkdir(parents=True, exist_ok=True)
    data = (buf * 32767).astype("<i2").tobytes()
    with wave.open(str(SOUNDS / name), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(data)


bell = ((1, 1.0), (2.76, 0.4), (5.4, 0.2))
write("chime.wav", render([(0, tone(880, 1.2, 3, bell)), (0.35, tone(1174.7, 1.2, 3, bell))], 1.6))
write("pulse.wav", render([(i * 0.16, tone(1760, 0.1, 25)) for i in range(4)], 1.0))
write("ripple.wav", render([(i * 0.12, tone(f, 0.5, 6, bell)) for i, f in
                            enumerate([523.3, 659.3, 784.0, 1046.5, 784.0, 659.3])], 1.4))
sweep_t = np.arange(int(RATE * 0.6)) / RATE
sweep = np.sin(2 * math.pi * (600 * sweep_t + 700 * sweep_t ** 2)) * np.minimum(1, sweep_t * 100) * np.exp(-2 * sweep_t)
write("beacon.wav", render([(0, sweep), (0.7, sweep)], 1.8))
write("silence.wav", np.zeros(RATE * 5))  # AlarmKit has no "no sound" option

# --- App icon: orange gradient with a white alarm clock --------------------
from PIL import Image, ImageDraw  # noqa: E402

S = 1024
img = Image.new("RGB", (S, S))
top, bottom = np.array([255, 159, 10]), np.array([255, 94, 58])
grad = np.linspace(0, 1, S)[:, None, None]
img = Image.fromarray((top * (1 - grad) + bottom * grad).repeat(S, axis=1).astype("uint8"))
d = ImageDraw.Draw(img)
cx, cy, r = S // 2, S // 2 + 40, 300
for side in (-1, 1):  # bells
    bx = cx + side * 250
    d.ellipse([bx - 110, cy - 400, bx + 110, cy - 180], fill="white")
for side in (-1, 1):  # feet
    d.line([cx + side * 180, cy + 240, cx + side * 260, cy + 340], fill="white", width=48)
d.ellipse([cx - r - 10, cy - r - 10, cx + r + 10, cy + r + 10], fill=tuple(bottom))
d.ellipse([cx - r, cy - r, cx + r, cy + r], fill="white")
hand = (255, 120, 30)
d.line([cx, cy, cx, cy - 200], fill=hand, width=40)
d.line([cx, cy, cx + 140, cy + 60], fill=hand, width=40)
d.ellipse([cx - 34, cy - 34, cx + 34, cy + 34], fill=hand)
img.save(ICON)
print("ok")
