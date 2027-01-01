"""Pixel art for the slot cabinet: dark wooden planks, turned posts, bulbs and coins.

Everything here is drawn one art pixel at a time. The renderer scales it up.
"""

from __future__ import annotations

import random
from functools import lru_cache

import numpy as np


def _rgb(code: str) -> tuple[int, int, int]:
    return tuple(int(code[i:i + 2], 16) for i in (1, 3, 5))


def _ramp(*codes: str) -> tuple[tuple[int, int, int], ...]:
    return tuple(_rgb(code) for code in codes)


# The same dark wood as the phone app in src/mobile/lib/theme.dart.
WOOD = _ramp("#120b07", "#1c0e0a", "#2a160b", "#341c0e", "#432414",
             "#522c14", "#6a3a1b", "#854c24", "#a2632f", "#bd7f42")
REEL = _ramp("#0a0707", "#100c0c", "#171211", "#1e1716", "#261d1b", "#332824", "#46372f")
GOLD = _ramp("#5a2e10", "#9a5a1a", "#c48c20", "#e8bc40", "#ffe68c", "#fff8dc")
INK = WOOD[0]
CREAM = _rgb("#fff4d6")
TAN = _rgb("#d2b482")
RED = _rgb("#e63030")

# Title colors: (upper, lower, depth).
TITLE_GOLD = (GOLD[4], GOLD[3], GOLD[0])
TITLE_TAN = (_rgb("#e6c896"), TAN, WOOD[3])
TITLE_RED = (_rgb("#ff7a64"), RED, _rgb("#5a1010"))

HEADER = 28
FOOTER = 32
GAP = 14
POST = 10
SIDE = 26  # wood left and right of the reels, where the bulbs sit
MARGIN = 3  # black edge around the reels
MIN_WIDTH, MIN_HEIGHT = 300, 196

# 10-pixel letters taken from the app's Jersey 10 font.
_SMALL = {
    "0": ".####. ###### ##..## ##..## ##..## ##..## ##..## ##..## ###### .####.",
    "1": "### ### .## .## .## .## .## .## .## .##",
    "2": ".#####. ####### ##...## ....### ...###. ..###.. .###... ###.... ####### #######",
    "3": ".#####. ####### ##...## .....## ..####. ..####. .....## ##...## ####### .#####.",
    "4": "....## ...### ..#### .##.## ##..## ##..## ###### ###### ....## ....##",
    "5": "###### ###### ##.... ##.... #####. .##### ....## ##..## ###### .####.",
    "6": ".#####. ####### ##...## ##..... ######. ####### ##...## ##...## ####### .#####.",
    "7": "###### ###### ....## ....## ...### ..###. ..###. ..##.. ..##.. ..##..",
    "8": ".#####. ####### ##...## ##...## .#####. ####### ##...## ##...## ####### .#####.",
    "9": ".#####. ####### ##...## ##...## ####### .###### .....## ##...## ####### .#####.",
    "A": "...#... ..###.. .#####. ###.### ##...## ##...## ####### ####### ##...## ##...##",
    "B": "######. ####### ##...## ##...## ######. ####### ##...## ##...## ####### ######.",
    "C": ".#####. ####### ###..## ##..... ##..... ##..... ##..... ###..## ####### .#####.",
    "D": "######. ####### ##..### ##...## ##...## ##...## ##...## ##..### ####### ######.",
    "E": "###### ###### ##.... ##.... #####. #####. ##.... ##.... ###### ######",
    "F": "###### ###### ##.... ##.... #####. #####. ##.... ##.... ##.... ##....",
    "G": ".#####. ####### ###..## ##..... ##.#### ##.#### ##...## ###..## ####### .#####.",
    "H": "##...## ##...## ##...## ##...## ####### ####### ##...## ##...## ##...## ##...##",
    "I": "## ## ## ## ## ## ## ## ## ##",
    "J": "....## ....## ....## ....## ....## ....## ....## ##.### ###### .####.",
    "K": "##..## ##..## ##..## ##.##. ####.. #####. ##.### ##..## ##..## ##..##",
    "L": "##... ##... ##... ##... ##... ##... ##... ##... ##### #####",
    "M": "##.....## ###...### ####.#### ######### ##.###.## ##..#..## ##.....## ##.....## ##.....## ##.....##",
    "N": "###...## ###...## ####..## ####..## #####.## ##.##.## ##.##### ##..#### ##..#### ##...###",
    "O": ".#####. ####### ###.### ##...## ##...## ##...## ##...## ###.### ####### .#####.",
    "P": "######. ####### ##...## ##...## ##...## ####### ######. ##..... ##..... ##.....",
    "Q": ".#####. ####### ###.### ##...## ##...## ##...## ##...## ###.### ####### .####..",
    "R": "######. ####### ##...## ##...## ##...## ######. ####### ##...## ##...## ##...##",
    "S": ".#####. ####### ##...## ##..... ######. .###### .....## ##...## ####### .#####.",
    "T": "###### ###### ..##.. ..##.. ..##.. ..##.. ..##.. ..##.. ..##.. ..##..",
    "U": "##...## ##...## ##...## ##...## ##...## ##...## ##...## ###.### ####### .#####.",
    "V": "##...## ##...## ##...## ##...## ##...## ##...## ###.### .#####. ..###.. ...#...",
    "W": "##..##..## ##..##..## ##..##..## ##..##..## ##..##..## ##..##..## ##..##..## ########## .###..###. ..#....#..",
    "X": "##...## ##...## ###.### .#####. ..###.. .#####. ###.### ##...## ##...## ##...##",
    "Y": "##....## ##....## ##....## ##....## ###..### .######. ..####.. ...##... ...##... ...##...",
    "Z": "######## ######## .....### ....###. ...###.. ..###... .###.... ###..... ######## ########",
}


def _rows(*parts) -> str:
    return " ".join(" ".join([p[0]] * p[1]) if isinstance(p, tuple) else p for p in parts)


_C = _rows("..#######. .######### ####...### ###.....##", ("###.......", 6), "###.....## ####...### .######### ..#######.")
_O = _rows("..######.. .########. ####..####", ("###....###", 8), "####..#### .########. ..######..")
_BAR, _STEM, _MID = "#########", "###......", "#######.."
_BIG = {
    "C": _C,
    "O": _O,
    "R": "########.. #########. ####..#### ###....### ###....### ####..#### #########. ########.. "
         "###.###... ###..###.. ###..####. ###...###. ###...#### ###....###",
    "W": _rows(("###.......###", 4), "###...#...###", ("###..###..###", 3),
               "###.#####.### ###.##.##.### ######.###### #####...##### .####...####. ..##.....##.."),
    "F": _rows((_BAR, 3), (_STEM, 3), (_MID, 3), (_STEM, 5)),
    "E": _rows((_BAR, 3), (_STEM, 3), (_MID, 3), (_STEM, 2), (_BAR, 3)),
    "D": _rows("#######... #########. ####..####", ("###....###", 8), "####..#### #########. #######..."),
    "S": "..######.. .########. ####..#### ###....### ###....... ####...... .#######.. ..#######. "
         "......#### .......### ###....### ####..#### .########. ..######..",
    "P": _rows("########.. #########. ####..####", ("###....###", 2), "####..#### #########. ########..", ("###.......", 6)),
    "I": _rows(("#######", 2), ("..###..", 10), ("#######", 2)),
    "N": "###....### ####...### ####...### #####..### #####..### ######.### ###.###### ###.###### "
         "###..##### ###..##### ###...#### ###...#### ###....### ###....###",
    "M": _rows("###......### ####....#### #####..#####", ("############", 2), "###.####.### ###..##..###",
               ("###......###", 7)),
    "A": _rows("...####... ..######.. .###..###.", ("###....###", 4), ("##########", 2), ("###....###", 5)),
    "T": _rows(("#########", 3), ("...###...", 11)),
    "H": _rows(("###....###", 6), ("##########", 2), ("###....###", 6)),
    "U": _rows(("###....###", 11), "####..#### .########. ..######.."),
    "Y": _rows(("###....###", 4), "####..#### .########. ..######..", ("...####...", 7)),
}

_BULB = "..ooo.. .ohhmo. ohwhmmo ohmmmmo ommmmdo .omddo. ..ooo.."
# Roll tokens: vivid gold coins with a white shine. No gem in the middle.
COIN_EDGE, COIN_SHADE, COIN_GOLD, COIN_LIGHT, COIN_SHINE = _ramp("#6a2800", "#ff9a00", "#ffd000", "#fff06a", "#ffffff")
COIN_GEM_DARK, COIN_GEM, COIN_GEM_LIGHT = COIN_SHADE, COIN_GOLD, COIN_LIGHT
_COIN = "....oooo.... ..oohwhhoo.. .ohwllllhho. ohhlllllllho ohllmmmmmldo ohlmmmmmmmdo .olmmmmmmdo. .odmmmmmdo.. ..odddddo... ....oooo...."
_COIN_ON = {"o": COIN_EDGE, "w": COIN_SHINE, "h": COIN_LIGHT, "l": COIN_LIGHT, "m": COIN_GOLD, "d": COIN_SHADE}
_COIN_OFF = {"o": WOOD[5], **{ch: WOOD[1] for ch in "whlmd"}}


def _glyph(rows: str) -> np.ndarray:
    return np.array([[ch == "#" for ch in row] for row in rows.split()])


def text_mask(text: str, big: bool = False) -> np.ndarray:
    font, height, gap, space = (_BIG, 14, 2, 5) if big else (_SMALL, 10, 1, 4)
    parts = []
    for ch in text.upper():
        if ch in font:
            parts += [_glyph(font[ch]), np.zeros((height, gap), bool)]
        else:
            parts.append(np.zeros((height, space), bool))
    return np.hstack(parts[:-1]) if parts else np.zeros((height, 1), bool)


def _shift(mask, dx, dy):
    out = np.zeros_like(mask)
    h, w = mask.shape
    out[max(dy, 0):h + min(dy, 0), max(dx, 0):w + min(dx, 0)] = mask[max(-dy, 0):h + min(-dy, 0), max(-dx, 0):w + min(-dx, 0)]
    return out


def _grow(mask):
    out = mask.copy()
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            out |= _shift(mask, dx, dy)
    return out


def label(text: str, color=CREAM) -> np.ndarray:
    """Small lettering with a one-pixel shadow, as RGBA."""
    mask = np.pad(text_mask(text), ((0, 1), (0, 1)))
    out = np.zeros(mask.shape + (4,), np.uint8)
    out[_shift(mask, 1, 1)] = (*INK, 255)
    out[mask] = (*color, 255)
    return out


def title(text: str, colors=TITLE_GOLD, big: bool = True) -> np.ndarray:
    """Chunky outlined lettering, as RGBA. The letters start one pixel in."""
    mask = np.pad(text_mask(text, big), ((1, 3), (1, 1)))
    body = mask | _shift(mask, 0, 1) | _shift(mask, 0, 2)
    out = np.zeros(mask.shape + (4,), np.uint8)
    out[_grow(body)] = (*INK, 255)
    out[body] = (*colors[2], 255)
    out[mask] = (*colors[0], 255)
    lower = mask.copy()
    lower[:1 + (mask.shape[0] - 4) * 6 // 10] = False
    out[lower] = (*colors[1], 255)
    return out


def _stamp(rows: str, colors: dict) -> np.ndarray:
    lines = rows.split()
    out = np.zeros((len(lines), len(lines[0]), 4), np.uint8)
    for y, line in enumerate(lines):
        for x, ch in enumerate(line):
            if ch in colors:
                out[y, x] = (*colors[ch], 255)
    return out


def coin(lit: bool, big: bool = False) -> np.ndarray:
    if big:
        return _big_coin(lit)
    return _stamp(_COIN, _COIN_ON if lit else _COIN_OFF)


@lru_cache(maxsize=2)
def _big_coin(lit: bool) -> np.ndarray:
    """The coin shown on the full-screen roll count."""
    n = 24
    yy, xx = np.mgrid[0:n, 0:n] - (n - 1) / 2
    d = np.hypot(xx, yy)
    toward = (xx + yy) / n
    out = np.zeros((n, n, 4), np.uint8)

    def fill(mask, color):
        out[mask] = (*color, 255)

    fill(d <= 12, COIN_EDGE if lit else WOOD[5])
    face = d <= 11
    if not lit:
        fill(face, WOOD[1])
        fill(face & (np.hypot(xx - 1.5, yy - 1.5) > 11), INK)
        return out
    fill(face, COIN_GOLD)
    fill(face & (toward > 0.25), COIN_SHADE)
    fill(face & (toward < -0.25), COIN_LIGHT)
    fill((d > 7.5) & (d <= 10.5) & (toward < -0.35) & (np.abs(xx - yy) < 8), COIN_SHINE)
    fill((np.abs(xx) <= 1.2) & (np.abs(yy) <= 5.5), COIN_LIGHT)
    fill((np.abs(yy) <= 1.2) & (np.abs(xx) <= 5.5), COIN_SHADE)
    return out


def shadow_sprite(rgba: np.ndarray) -> np.ndarray:
    """Add the hard drop shadow that sits under each food."""
    h, w = rgba.shape[:2]
    out = np.zeros((h + 2, w + 1, 4), np.uint8)
    solid = rgba[..., 3] > 127
    out[2:, 1:][solid] = (0, 0, 0, 150)
    out[:h, :w][solid] = rgba[solid]
    out[:h, :w, 3][solid] = 255
    return out


class _Levels:
    """A grid of shades in one color ramp, so light and shadow stay in palette."""

    def __init__(self, w, h, ramp=WOOD, level=1):
        self.w, self.h, self.ramp = w, h, ramp
        self.a = np.full((h, w), level, np.int16)

    def _cut(self, x, y, w, h):
        return slice(max(0, y), max(0, min(self.h, y + h))), slice(max(0, x), max(0, min(self.w, x + w)))

    def rect(self, x, y, w, h, level):
        self.a[self._cut(x, y, w, h)] = max(0, min(len(self.ramp) - 1, level))

    def adj(self, x, y, w, h, d):
        cut = self._cut(x, y, w, h)
        self.a[cut] = np.clip(self.a[cut] + d, 0, len(self.ramp) - 1)

    def rgb(self) -> np.ndarray:
        return np.array(self.ramp, np.uint8)[self.a]


def _plank(g: _Levels, x, y, w, h, b, seed, grain=1.0, knot=True, hi=1):
    rng = random.Random(seed * 7919 + x * 31 + y)

    def r(u, v, length, level):
        u0, u1 = max(0, u), min(w, u + length)
        if u1 > u0 and 0 <= v < h:
            g.rect(x + u0, y + v, u1 - u0, 1, level)

    g.rect(x, y, w, h, b)
    r(0, 0, w, b + hi)
    if h >= 8:
        u = rng.randint(0, 10)
        while u < w:
            n = rng.randint(6, 22)
            r(u, 1, n, b + 1)
            u += n + rng.randint(10, 40)
    r(0, h - 1, w, b - 2)
    if h >= 7:
        r(0, h - 2, w, b - 1)
        u = rng.randint(0, 12)
        while u < w:
            n = rng.randint(5, 16)
            r(u, h - 3, n, b - 1)
            u += n + rng.randint(14, 40)
    if h < 6:
        return
    for _ in range(int(w * h / 260 * grain + 0.5)):
        v = rng.randint(3, max(3, h - 5))
        u = rng.randint(-4, max(0, w - 10))
        first, second = rng.randint(5, 16), rng.randint(4, 12)
        level = b - 1 if rng.random() < 0.75 else b + 1
        r(u, v, first, level)
        if rng.random() < 0.6 and 3 < v + 1 < h - 4:
            r(u + first, v + 1, second, level)
    if knot and h >= 10 and w > 50 and rng.random() < 0.55:
        u, v = rng.randint(14, w - 20), rng.randint(4, h - 6)
        r(u - 8, v, 6, b - 1)
        r(u + 6, v, 7, b - 1)
        r(u - 1, v - 2, 6, b - 1)
        r(u - 1, v + 2, 6, b - 1)
        for dv in (-1, 0, 1):
            r(u - 2, v + dv, 8, b - 1)
        r(u + 1, v, 2, b - 2)


def _wall(g: _Levels, b=3, seed=4, pitch=12):
    rng = random.Random(seed)
    g.rect(0, 0, g.w, g.h, max(0, b - 2))
    k = 0
    for y in range(0, g.h, pitch):
        t = min(pitch - 1, g.h - y)
        u = -rng.randint(0, 110)
        while u < g.w:
            n = rng.randint(50, 110)
            u0, u1 = max(0, u), min(g.w, u + n)
            level = b + rng.choice((0, 0, 1))
            k += 1
            if u1 - u0 > 2 and t > 2:
                _plank(g, u0, y, u1 - u0, t, level, seed * 100 + k)
            u += n + 1


def wood_strip(w: int, h: int) -> np.ndarray:
    """A short dark-wood plank for the Wi-Fi footer."""
    g = _Levels(w, h, WOOD, 2)
    _plank(g, 0, 0, w, h, 3, 21, grain=0.4, knot=False, hi=1)
    g.rect(0, 0, w, 1, 5)
    return g.rgb()


def paste(dst, src, x, y):
    """Draw RGBA pixels onto an RGB array."""
    h, w = src.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(dst.shape[1], x + w), min(dst.shape[0], y + h)
    if x1 <= x0 or y1 <= y0:
        return
    src = src[y0 - y:y1 - y, x0 - x:x1 - x]
    region = dst[y0:y1, x0:x1]
    alpha = src[..., 3:].astype(np.uint16)
    region[:] = (src[..., :3] * alpha + region * (255 - alpha)) // 255


def _bulb(g: _Levels, x, y, lit):
    if lit:
        g.adj(x - 1, y + 1, 9, 5, 1)
        g.adj(x + 1, y - 1, 5, 1, 1)
        g.adj(x + 1, y + 7, 5, 1, 1)


def _bulb_art(lit):
    if lit:
        return _stamp(_BULB, {"o": GOLD[0], "w": GOLD[5], "h": GOLD[4], "m": GOLD[3], "d": GOLD[2]})
    return _stamp(_BULB, {"o": INK, "w": WOOD[7], "h": WOOD[5], "m": WOOD[4], "d": WOOD[3]})


_PROFILE = {
    10: (0, 1, 2, 2, 1, 0, 0, -1, -1, -2),
    12: (0, 1, 2, 2, 1, 1, 0, 0, -1, -1, -2, -2),
    14: (0, 1, 2, 2, 1, 1, 1, 0, 0, 0, -1, -1, -2, -2),
}


def post(h: int, seed: int) -> np.ndarray:
    """A turned wooden post between two reels. It is GAP + 4 wide, overhanging each reel by 2."""
    width = GAP + 4
    g = _Levels(width, h, WOOD, 0)
    solid = np.zeros((h, width), bool)
    x, b = (width - POST) // 2, 6

    def column(cx, cy, cw, ch):
        g.rect(cx - 1, cy, cw + 2, ch, 0)
        solid[cy:cy + ch, cx - 1:cx + cw + 1] = True
        for i, d in enumerate(_PROFILE[cw]):
            g.rect(cx + i, cy, 1, ch, b + d)

    column(x, 0, POST, h)
    rng = random.Random(seed)
    for _ in range(h // 22):
        g.adj(x + rng.randint(2, POST - 3), rng.randint(10, h - 20), 1, rng.randint(5, 12), -1)
    for cy, ch, ext in ((1, 5, 2), (9, 3, 1), (h - 6, 5, 2), (h - 12, 3, 1), (h // 2 - 3, 6, 1)):
        g.rect(x - ext, cy - 1, POST + 2 * ext, ch + 2, 0)
        solid[cy - 1:cy + ch + 1, x - ext:x + POST + ext] = True
        column(x - ext, cy, POST + 2 * ext, ch)
        g.adj(x - ext, cy, POST + 2 * ext, 1, 1)
        g.adj(x - ext, cy + ch - 1, POST + 2 * ext, 1, -1)
    g.adj(0, 0, width, 3, -2)
    g.adj(0, 3, width, 4, -1)
    g.adj(0, h - 3, width, 3, -2)
    g.adj(0, h - 7, width, 4, -1)
    out = np.zeros((h, width, 4), np.uint8)
    out[..., :3] = g.rgb()
    out[..., 3] = solid * 255
    return out


SEAM = _rgb("#4a3a32")


def drum(w: int, h: int, col: int) -> np.ndarray:
    """The banded face of one reel, with a glint of glass on the outer reels."""
    g = _Levels(w, h, REEL, 0)

    def level(j):
        d = min(j, h - 1 - j)
        return sum(d >= edge for edge in (3, 8, 17, 32))

    for j in range(h):
        lv = level(j)
        g.rect(0, j, w, 1, lv)
        if lv >= 2 and level(j - 1 if j < h // 2 else j + 1) == lv - 1:
            g.a[j, j % 2::2] = lv - 1
    g.adj(0, 0, 2, h, -1)
    g.adj(w - 3, 0, 3, h, -1)
    g.adj(w - 1, 0, 1, h, -1)
    if col == 0:
        for i in range(20):
            g.adj(4 + 19 - i, 6 + i, 4, 1, 2)
        for i in range(13):
            g.adj(4 + 26 - i, 8 + i, 1, 1, 2)
    elif col == 2:
        for i in range(10):
            g.adj(w - 16 + 9 - i, h - 18 + i, 2, 1, 2)
    return g.rgb()


class Layout:
    """Where everything sits, in art pixels."""

    def __init__(self, w: int, h: int):
        self.w, self.h = w, h
        self.footer_top = h - FOOTER
        room = self.footer_top - HEADER - 14
        self.cell_h = min(room // 3, 52)
        self.cell_w = min((w - 2 * SIDE - 2 * GAP) // 3, 120)
        self.reel_h = 3 * self.cell_h
        self.bank_w = 3 * self.cell_w + 2 * GAP
        self.left = (w - self.bank_w) // 2
        self.top = HEADER + 1 + (self.footer_top - HEADER - 1 - self.reel_h) // 2

    def reel_x(self, col: int) -> int:
        return self.left + col * (self.cell_w + GAP)


@lru_cache(maxsize=12)
def cabinet(w: int, h: int, lights: str = "idle", header_bulbs: bool = False) -> np.ndarray:
    """The wooden cabinet behind the reels. lights is idle, spin or win."""
    lay = Layout(w, h)
    g = _Levels(w, h)
    _wall(g)
    _plank(g, 0, 0, w, HEADER, 4, 11, grain=0.6, knot=False)
    g.rect(0, HEADER, w, 1, 0)
    g.adj(0, HEADER + 1, w, 3, -2)
    g.rect(0, lay.footer_top - 1, w, 1, 0)
    _plank(g, 0, lay.footer_top, w, FOOTER, 4, 12, grain=0.6, knot=False, hi=2)

    def lit(i):
        return lights == "win" or (i % 2 == (1 if lights == "spin" else 0))

    bulbs = []
    count = max(3, (lay.reel_h - 4) // 19)
    side = (lay.left - MARGIN - 7) // 2
    for i in range(count):
        y = lay.top + round(6 + i * (lay.reel_h - 19) / (count - 1))
        bulbs += [(side, y, lit(i)), (w - side - 7, y, lit(i))]
    if header_bulbs:
        for i in range((w // 2 - 70) // 18):
            bulbs += [(14 + i * 18, 9, lit(i)), (w - 21 - i * 18, 9, lit(i))]
    for x, y, on in bulbs:
        _bulb(g, x, y, on)
    g.rect(lay.left - MARGIN, lay.top + lay.reel_h + MARGIN, lay.bank_w + 2 * MARGIN, 1, 6)
    rgb = g.rgb()
    rgb[lay.top - MARGIN:lay.top + lay.reel_h + MARGIN, lay.left - MARGIN:lay.left + lay.bank_w + MARGIN] = REEL[0]
    for x, y, on in bulbs:
        paste(rgb, _bulb_art(on), x, y)
    return rgb


@lru_cache(maxsize=4)
def boards(w: int, h: int, panels: int) -> np.ndarray:
    """A full screen of planks, with a heavy timber edge on each panel."""
    g = _Levels(w, h)
    _wall(g, seed=7 + panels)
    edge = 8
    for i in range(panels):
        x0, x1 = w * i // panels, w * (i + 1) // panels
        g.adj(x0, 0, x1 - x0, edge + 4, -2)
        g.adj(x0, 0, edge + 3, h, -2)
        for x in (x0, x1 - edge):
            g.rect(x, 0, edge, h, 0)
            g.rect(x + 1, 0, edge - 2, h, 5)
            g.rect(x + 1, 0, 1, h, 6)
            g.rect(x + edge - 2, 0, 1, h, 3)
            rng = random.Random(i * 10 + x)
            for _ in range(h // 30):
                g.adj(x + rng.randint(3, 5), rng.randint(0, h - 12), 1, rng.randint(5, 12), -1)
        for y in (0, h - edge):
            g.rect(x0, y, x1 - x0, edge, 0)
            _plank(g, x0 + 1, y + 1, x1 - x0 - 2, edge - 2, 5, 20 + i + y, hi=2)
    return g.rgb()
