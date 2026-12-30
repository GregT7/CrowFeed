#!/usr/bin/env python3
"""Generate original CrowFeed PNG symbols and WAV cues. No downloaded media."""

from __future__ import annotations

import argparse
import math
import struct
import wave
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

from big_foods import draw_big_food, white_outline
from config import REPO_ROOT
from slot_game import timeline
from small_foods import draw_small_food

ASSETS = REPO_ROOT / "assets"
FOODS_DIR = ASSETS / "foods"
AUDIO_DIR = ASSETS / "audio"

SAMPLE_RATE = 44100


def _ensure_dirs() -> None:
    FOODS_DIR.mkdir(parents=True, exist_ok=True)
    (FOODS_DIR / "small").mkdir(parents=True, exist_ok=True)
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)


def _new_symbol(size: int = 256) -> tuple[Image.Image, ImageDraw.ImageDraw]:
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    return image, ImageDraw.Draw(image)


def _circle(draw: ImageDraw.ImageDraw, xy, fill, outline=None, width=1) -> None:
    draw.ellipse(xy, fill=fill, outline=outline, width=width)


def draw_peanuts() -> Image.Image:
    return draw_big_food("peanuts")


def draw_blueberries() -> Image.Image:
    image, draw = _new_symbol()
    berries = (
        ((78, 118, 138, 178), (46, 78, 168, 255)),
        ((118, 108, 182, 172), (58, 96, 196, 255)),
        ((96, 72, 160, 136), (38, 64, 150, 255)),
    )
    for box, color in berries:
        _circle(draw, box, color, outline=(18, 28, 78, 255), width=5)
        hx0, hy0, hx1, hy1 = box
        _circle(draw, (hx0 + 14, hy0 + 12, hx0 + 30, hy0 + 26), (170, 200, 255, 200))
        cx = (hx0 + hx1) // 2
        cy = hy0 + 10
        draw.polygon([(cx, cy - 10), (cx - 8, cy + 4), (cx + 8, cy + 4)], fill=(34, 92, 48, 255))
    return white_outline(image, 6)


def draw_grapes() -> Image.Image:
    return draw_big_food("grapes")


def draw_mealworms() -> Image.Image:
    return draw_big_food("mealworms")


def draw_blank() -> Image.Image:
    """Empty reel cell. It is not a hopper food and is never dispensed."""
    image, draw = _new_symbol()
    draw.rounded_rectangle((36, 36, 219, 219), radius=28, fill=(28, 22, 20, 255), outline=(168, 112, 36, 255), width=14)
    draw.rounded_rectangle((64, 64, 191, 191), radius=16, outline=(92, 64, 32, 255), width=8)
    draw.rectangle((92, 120, 164, 136), fill=(92, 70, 42, 255))
    image = _pixelated(image, 8)
    return white_outline(image, 6)


FOOD_DRAWERS = {
    "peanuts": draw_peanuts,
    "blueberries": draw_blueberries,
    "grapes": draw_grapes,
    "mealworms": draw_mealworms,
    "blank": draw_blank,
}


def draw_win_outline() -> Image.Image:
    image = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.rectangle((6, 6, 249, 249), outline=(255, 214, 48, 255), width=14)
    draw.rectangle((22, 22, 233, 233), outline=(255, 244, 170, 255), width=4)
    return image


def _font(size: int) -> ImageFont.ImageFont:
    for name in ("arial.ttf", "segoeui.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _pixelated(image: Image.Image, block: int) -> Image.Image:
    """Snap an image onto a coarse pixel grid with hard edges."""
    w, h = image.size
    small = image.resize((w // block, h // block), Image.NEAREST)
    return small.resize((w, h), Image.NEAREST)


def draw_lose() -> Image.Image:
    image = Image.new("RGBA", (160, 40), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    draw.fontmode = "1"
    draw.rectangle((2, 2, 157, 37), fill=(42, 24, 16, 255), outline=(232, 188, 64, 255), width=2)
    draw.rectangle((5, 5, 154, 34), outline=(120, 62, 28, 255), width=1)
    draw.text((80, 20), "NO MATCH", font=_font(16), fill=(255, 230, 160, 255), anchor="mm")
    return image.resize((640, 160), Image.NEAREST)


def draw_out_of_food() -> Image.Image:
    image = Image.new("RGBA", (900, 420), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    # High-contrast empty bowl plus a bold X so the stop state is crow-readable.
    draw.rectangle((24, 16, 876, 404), fill=(48, 12, 12, 255), outline=(255, 214, 64, 255), width=20)
    draw.ellipse((70, 150, 390, 390), fill=(28, 18, 12, 255), outline=(255, 220, 40, 255), width=20)
    draw.ellipse((110, 190, 350, 300), fill=(12, 8, 6, 255), outline=(255, 220, 40, 255), width=12)
    draw.polygon([(90, 210), (370, 210), (340, 250), (120, 250)], fill=(255, 220, 40, 255))
    draw.line((470, 70, 820, 360), fill=(230, 36, 36, 255), width=40)
    draw.line((820, 70, 470, 360), fill=(230, 36, 36, 255), width=40)
    return _pixelated(image, 10)


def _envelope(n: int, attack: float, release: float) -> list[float]:
    env = [1.0] * n
    a = max(1, int(n * attack))
    r = max(1, int(n * release))
    for i in range(a):
        env[i] = i / a
    for i in range(r):
        env[n - 1 - i] *= i / r
    return env


def _tone(freq: float, duration: float, volume: float = 0.45, attack: float = 0.02, release: float = 0.08, wave_name: str = "sine") -> list[int]:
    n = int(SAMPLE_RATE * duration)
    env = _envelope(n, attack, release)
    samples = []
    for i in range(n):
        t = i / SAMPLE_RATE
        phase = 2.0 * math.pi * freq * t
        if wave_name == "square":
            raw = 1.0 if math.sin(phase) >= 0 else -1.0
        elif wave_name == "saw":
            raw = 2.0 * ((freq * t) % 1.0) - 1.0
        elif wave_name == "triangle":
            raw = 2.0 * abs(2.0 * ((freq * t) % 1.0) - 1.0) - 1.0
        else:
            raw = math.sin(phase)
        samples.append(int(max(-32767, min(32767, raw * env[i] * volume * 32767))))
    return samples


def _mix(*tracks: list[int]) -> list[int]:
    length = max(len(track) for track in tracks)
    out = [0] * length
    for track in tracks:
        for i, sample in enumerate(track):
            out[i] += sample
    peak = max(1, max(abs(v) for v in out))
    if peak > 32767:
        scale = 32767 / peak
        out = [int(v * scale) for v in out]
    return out


def _concat(*tracks: list[int]) -> list[int]:
    out: list[int] = []
    for track in tracks:
        out.extend(track)
    return out


def _full_volume(samples: list[int]) -> list[int]:
    """Scale a cue to just under the loudest a WAV can go without distorting."""
    scale = 0.95 * 32767 / max(1, max(abs(v) for v in samples))
    return [int(v * scale) for v in samples]


def _silence(duration: float) -> list[int]:
    return [0] * int(SAMPLE_RATE * duration)


def _noise(duration: float, volume: float = 0.2, attack: float = 0.01, release: float = 0.08) -> list[int]:
    n = int(SAMPLE_RATE * duration)
    env = _envelope(n, attack, release)
    samples = []
    state = 1234567
    for i in range(n):
        state = (1103515245 * state + 12345) & 0x7FFFFFFF
        raw = (state / 0x40000000) - 1.0
        samples.append(int(max(-32767, min(32767, raw * env[i] * volume * 32767))))
    return samples


def cue_spin() -> list[int]:
    # One ratchet tick. Audio.play_ticks() places it each time a food passes.
    return _mix(
        _tone(920, 0.018, volume=0.18, attack=0.002, release=0.5, wave_name="square"),
        _noise(0.018, volume=0.12, attack=0.001, release=0.6),
    )


def cue_column_stop() -> list[int]:
    thud = _tone(92, 0.22, volume=0.62, attack=0.003, release=0.72, wave_name="triangle")
    wood = _tone(184, 0.12, volume=0.28, attack=0.002, release=0.65, wave_name="sine")
    latch = _tone(1240, 0.035, volume=0.28, attack=0.001, release=0.55, wave_name="square")
    click = _noise(0.04, volume=0.22, attack=0.001, release=0.7)
    return _mix(thud, wood, latch, click)


def cue_win() -> list[int]:
    notes = [
        _tone(523.25, 0.12, volume=0.50, wave_name="sine"),
        _tone(659.25, 0.12, volume=0.50, wave_name="sine"),
        _tone(783.99, 0.12, volume=0.50, wave_name="sine"),
        _tone(1046.5, 0.34, volume=0.42, wave_name="sine"),
    ]
    # Quiet overtones, so the last note leaves room for the whole tune to be loud.
    bell = _tone(1318.5, 0.28, volume=0.10, attack=0.005, release=0.55)
    body = _concat(*notes)
    sparkle = _silence(0.36) + bell
    shimmer = _tone(1568.0, 0.18, volume=0.06, attack=0.01, release=0.6)
    return _full_volume(_mix(body, sparkle, _silence(0.42) + shimmer))


def cue_lose() -> list[int]:
    # The opposite of the win fanfare: three falling notes, the last one sagging.
    n = int(SAMPLE_RATE * 0.55)
    env = _envelope(n, 0.01, 0.6)
    sag = []
    phase = 0.0
    for i in range(n):
        phase += 2.0 * math.pi * (262.0 - 82.0 * (i / n)) / SAMPLE_RATE
        sag.append(int(math.sin(phase) * env[i] * 0.46 * 32767))
    return _full_volume(_concat(
        _tone(392.0, 0.17, volume=0.40, release=0.3, wave_name="sine"),
        _silence(0.03),
        _tone(330.0, 0.17, volume=0.40, release=0.3, wave_name="sine"),
        _silence(0.03),
        sag,
    ))


def cue_drop() -> list[int]:
    # A long fall, then a soft landing.
    fall = _sweep(420.0, 160.0, 0.9, 0.40)
    bounce = _silence(0.85) + _mix(
        _tone(140, 0.4, volume=0.42, attack=0.004, release=0.62, wave_name="triangle"),
        _noise(0.08, volume=0.12, attack=0.002, release=0.7),
    )
    return _mix(fall, bounce)


def cue_busy() -> list[int]:
    buzz = _tone(220, 0.25, volume=0.30, attack=0.004, release=0.25, wave_name="square")
    deny = _tone(165, 0.4, volume=0.26, attack=0.004, release=0.3, wave_name="square")
    return _concat(buzz, _silence(0.12), deny)


def cue_out_of_food() -> list[int]:
    low = _tone(98, 2.0, volume=0.40, attack=0.03, release=0.14, wave_name="triangle")
    fall = []
    n = int(SAMPLE_RATE * 2.0)
    env = _envelope(n, 0.03, 0.16)
    for i in range(n):
        t = i / SAMPLE_RATE
        freq = 196.0 - 70.0 * (i / n)
        raw = math.sin(2.0 * math.pi * freq * t)
        fall.append(int(raw * env[i] * 0.28 * 32767))
    empty = _silence(0.4) + _tone(82, 0.6, volume=0.32, attack=0.01, release=0.4, wave_name="sine")
    return _mix(low, fall, empty)


def _sweep(low: float, high: float, duration: float, volume: float) -> list[int]:
    """A soft wooden slide. Kept quiet so the door motion does not sting."""
    n = int(SAMPLE_RATE * duration)
    env = _envelope(n, 0.35, 0.45)
    samples = []
    phase = 0.0
    for i in range(n):
        t = i / max(n - 1, 1)
        freq = low + (high - low) * t
        phase += 2.0 * math.pi * freq / SAMPLE_RATE
        tone = math.sin(phase) + 0.18 * math.sin(phase * 2.0)
        samples.append(int(tone * env[i] * volume * 32767))
    return samples


def cue_start() -> list[int]:
    # Timed to SlotRenderer.render_start: a note per food, shutters open, chord.
    notes = [
        _silence(timeline.FOOD_GAP_S * i) + _tone(freq, timeline.FOOD_NOTE_S, volume=0.40, attack=0.01, release=0.6, wave_name="triangle")
        for i, freq in enumerate((392.0, 440.0, 523.25, 587.33))
    ]
    chord = [
        _silence(timeline.START_CHORD_S) + _tone(freq, 1.8, volume=0.22, attack=0.01, release=0.7, wave_name="sine")
        for freq in (783.99, 987.77, 1174.66)
    ]
    return _mix(*notes, _silence(timeline.START_OPEN_S) + _sweep(140.0, 260.0, timeline.SHUTTER_S, 0.10), *chord)


def cue_count() -> list[int]:
    # A soft, low wooden pluck that fades out quickly.
    n = int(SAMPLE_RATE * timeline.COUNT_SOUND_S)
    samples = []
    for i in range(n):
        t = i / SAMPLE_RATE
        attack = min(1.0, t / 0.006)
        fade = max(0.0, 1.0 - i / n)
        body = math.sin(2.0 * math.pi * 392.0 * t) * math.exp(-t * 22.0)
        overtone = 0.25 * math.sin(2.0 * math.pi * 784.0 * t) * math.exp(-t * 45.0)
        samples.append(int((body + overtone) * attack * fade * 0.3 * 32767))
    return samples


def cue_end() -> list[int]:
    # Timed to SlotRenderer.render_end: shutters close, thud, a note per food leaving.
    thud = _silence(timeline.END_THUD_S) + _mix(
        _tone(80, 0.8, volume=0.60, attack=0.003, release=0.7, wave_name="triangle"),
        _noise(0.08, volume=0.18, attack=0.001, release=0.7),
    )
    notes = [
        _silence(timeline.END_FOODS_S + timeline.FOOD_GAP_S * i)
        + _tone(freq, timeline.FOOD_NOTE_S, volume=0.38, attack=0.01, release=0.6, wave_name="triangle")
        for i, freq in enumerate((587.33, 523.25, 440.0, 392.0))
    ]
    last = _silence(timeline.END_DIM_S) + _tone(196.0, 2.2, volume=0.42, attack=0.02, release=0.75, wave_name="triangle")
    return _mix(_silence(timeline.END_CLOSE_S) + _sweep(260.0, 140.0, timeline.SHUTTER_S, 0.10), thud, *notes, last)


# Cues built from slot_game/timeline.py.
TIMED_CUES = ("start", "count", "end")

CUE_BUILDERS = {
    "spin": cue_spin,
    "column_stop": cue_column_stop,
    "win": cue_win,
    "lose": cue_lose,
    "drop": cue_drop,
    "busy": cue_busy,
    "out_of_food": cue_out_of_food,
    "start": cue_start,
    "count": cue_count,
    "end": cue_end,
}


def write_wav(path: Path, samples: list[int]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "w") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(SAMPLE_RATE)
        frames = b"".join(struct.pack("<h", int(max(-32767, min(32767, s)))) for s in samples)
        handle.writeframes(frames)


def generate_all(force: bool = False, timed: bool = False) -> list[Path]:
    _ensure_dirs()
    written: list[Path] = []

    for food, drawer in FOOD_DRAWERS.items():
        path = FOODS_DIR / f"{food}.png"
        # Keep the hand-authored pixel-art reel symbols unless they are missing.
        if not path.is_file():
            drawer().save(path)
            written.append(path)
        elif force:
            written.append(path)
        small = FOODS_DIR / "small" / f"{food}.png"
        if force or not small.is_file():
            draw_small_food(food).save(small)
            written.append(small)

    extras = {
        ASSETS / "win_outline.png": draw_win_outline,
        ASSETS / "lose.png": draw_lose,
        ASSETS / "out_of_food.png": draw_out_of_food,
    }
    for path, drawer in extras.items():
        if force or not path.is_file():
            drawer().save(path)
            written.append(path)

    for cue, builder in CUE_BUILDERS.items():
        path = AUDIO_DIR / f"{cue}.wav"
        if force or (timed and cue in TIMED_CUES) or not path.is_file():
            write_wav(path, builder())
            written.append(path)

    return written


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate original CrowFeed PNG and WAV assets.")
    parser.add_argument("--force", action="store_true", help="Rewrite assets even if they already exist.")
    parser.add_argument("--timed", action="store_true", help="Rewrite the sounds timed by slot_game/timeline.py.")
    args = parser.parse_args()
    written = generate_all(force=args.force, timed=args.timed)
    if written:
        for path in written:
            print(path.relative_to(REPO_ROOT))
    else:
        print("All assets already present.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
