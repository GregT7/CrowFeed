"""40x40 food symbols for the reels, scaled up to 256x256."""

from __future__ import annotations

import math

from PIL import Image, ImageFilter

GRID = 40


class _Grid:
    def __init__(self):
        self.pixels: dict[tuple[int, int], tuple[int, int, int]] = {}

    def part(self, inside, outline, shades, center=None, reach=None):
        """Fill a shape with a one-pixel outline and banded shading from the top left."""
        cells = {(x, y) for y in range(GRID) for x in range(GRID) if inside(x + 0.5, y + 0.5)}
        cells = {
            (x, y)
            for x, y in cells
            if sum(n in cells for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))) > 1
        }
        if not cells:
            return cells
        cx, cy = center or (sum(x for x, _ in cells) / len(cells), sum(y for _, y in cells) / len(cells))
        reach = reach or max(math.hypot(x - cx, y - cy) for x, y in cells) or 1
        for x, y in cells:
            if any(n not in cells for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))):
                self.pixels[(x, y)] = outline
                continue
            # Distance from a light spot near the top left.
            d = math.hypot(x - (cx - reach * 0.4), y - (cy - reach * 0.45)) / (reach * 1.9)
            level = min(len(shades) - 1, int(d * len(shades)))
            self.pixels[(x, y)] = shades[len(shades) - 1 - level]
        return cells

    def dot(self, x, y, color):
        self.pixels[(int(x), int(y))] = color

    def tint(self, x, y, color, skip):
        cell = (int(x), int(y))
        if self.pixels.get(cell) not in (None, skip):
            self.pixels[cell] = color

    def image(self) -> Image.Image:
        small = Image.new("RGBA", (GRID, GRID), (0, 0, 0, 0))
        for (x, y), color in self.pixels.items():
            if 0 <= x < GRID and 0 <= y < GRID:
                small.putpixel((x, y), (*color, 255))
        return white_outline(small, 1)


def white_outline(image: Image.Image, width: int) -> Image.Image:
    """Surround a sprite with a white outline and fit it into 256x256."""
    w, h = image.size
    padded = Image.new("RGBA", (w + 2 * width, h + 2 * width), (0, 0, 0, 0))
    padded.paste(image, (width, width))
    mask = padded.getchannel("A").filter(ImageFilter.MaxFilter(2 * width + 1))
    out = Image.new("RGBA", padded.size, (255, 255, 255, 0))
    out.putalpha(mask)
    out.alpha_composite(padded)
    return out.resize((256, 256), Image.NEAREST)


def _ellipse(cx, cy, rx, ry, angle=0.0):
    ca, sa = math.cos(angle), math.sin(angle)

    def inside(x, y):
        dx, dy = x - cx, y - cy
        u, v = dx * ca + dy * sa, -dx * sa + dy * ca
        return (u / rx) ** 2 + (v / ry) ** 2 <= 1

    return inside


def _union(*parts):
    return lambda x, y: any(part(x, y) for part in parts)


def _peanut(g: _Grid, cx, cy, angle, shades, outline, net):
    ca, sa = math.cos(angle), math.sin(angle)

    def at(u, v=0.0):
        return cx + ca * u - sa * v, cy + sa * u + ca * v

    lobes = ((-8.0, 8.6, 7.8), (8.0, 8.2, 7.4))
    shape = _union(*(_ellipse(*at(u), rx, ry, angle) for u, rx, ry in lobes), _ellipse(cx, cy, 7, 5.2, angle))
    cells = g.part(shape, outline, shades)
    # Shade each lobe on its own so the waist reads.
    for x, y in cells:
        if g.pixels[(x, y)] == outline:
            continue
        dx, dy = x + 0.5 - cx, y + 0.5 - cy
        u, v = dx * ca + dy * sa, -dx * sa + dy * ca
        lu, rx, ry = min(lobes, key=lambda lobe: abs(u - lobe[0]))
        lx, ly = at(lu)
        d = math.hypot(x - (lx - rx * 0.4), y - (ly - rx * 0.45)) / (rx * 1.9)
        level = min(len(shades) - 1, int(d * len(shades)))
        color = shades[len(shades) - 1 - level]
        if abs(u) < 1.2:
            color = shades[max(0, len(shades) - 2 - level)]
        a, b = round(u + v), round(u - v)
        if a % 5 == 0 and b % 5 in (0, 1) or b % 5 == 0 and a % 5 in (0, 1):
            color = net if level < 2 else shades[0]
        g.pixels[(x, y)] = color
    for lu, rx, ry in lobes:
        lx, ly = at(lu)
        for ox, oy in ((-4, -3), (-3, -4), (-4, -4), (-2, -4)):
            g.tint(lx + ox, ly + oy, (255, 246, 200), outline)


def _peanuts() -> Image.Image:
    g = _Grid()
    outline = (96, 40, 8)
    _peanut(g, 24, 19, math.radians(-72),
            ((170, 78, 16), (208, 112, 24), (236, 150, 40), (252, 188, 76)), outline, (178, 82, 18))
    _peanut(g, 15.5, 21, math.radians(-108),
            ((190, 92, 18), (226, 130, 30), (250, 170, 52), (255, 208, 100)), outline, (196, 96, 20))
    return g.image()


def _curve(points, steps=40):
    """Sample a quadratic curve through start, control, and end."""
    (x0, y0), (x1, y1), (x2, y2) = points
    out = []
    for i in range(steps + 1):
        t = i / steps
        u = 1 - t
        out.append((t, u * u * x0 + 2 * u * t * x1 + t * t * x2, u * u * y0 + 2 * u * t * y1 + t * t * y2))
    return out


def _grape_leaf(g: _Grid, base, tip, width):
    """A simple pointed leaf in two greens with an outline."""
    (x0, y0), (x1, y1) = base, tip
    length = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / length, (y1 - y0) / length

    def local(x, y):
        dx, dy = x - x0, y - y0
        return (dx * ux + dy * uy) / length, -dx * uy + dy * ux

    def inside(x, y):
        t, v = local(x, y)
        return 0 <= t <= 1 and abs(v) <= width * math.sin(math.pi * t) ** 0.9

    outline = (14, 72, 26)
    for x, y in g.part(inside, outline, ((70, 200, 50),)):
        if g.pixels[(x, y)] != outline:
            _, v = local(x + 0.5, y + 0.5)
            g.pixels[(x, y)] = (140, 236, 64) if v * ux < 0 else (56, 184, 52)


def _grapes() -> Image.Image:
    g = _Grid()
    outline = (46, 8, 70)
    shades = ((104, 22, 164), (142, 38, 210), (180, 70, 240), (214, 126, 255))
    warm = ((124, 20, 150), (164, 38, 196), (204, 72, 228), (234, 130, 250))
    stem = _curve(((21, 17), (22, 8), (29, 4))) + _curve(((21, 13), (20, 12), (18, 11)), 10)
    g.part(_union(*(_ellipse(x, y, 1.8, 1.8) for _, x, y in stem)), (70, 34, 10),
           ((120, 66, 22), (150, 88, 30), (184, 116, 46)))
    _grape_leaf(g, (19, 11), (4, 3), 4.6)

    bunch = (
        (20.5, 35.5, 4.3),
        (16.5, 31.5, 4.5), (24.5, 31, 4.4),
        (12.5, 26.5, 4.6), (20.5, 27, 4.8), (28, 25.5, 4.5),
        (9.5, 21, 4.5), (16, 21.5, 4.9), (24, 21, 4.9), (31, 20.5, 4.3),
        (13, 16, 4.4), (20, 15.5, 4.7), (27, 15.5, 4.4),
    )
    for i, (cx, cy, r) in enumerate(bunch):
        g.part(_ellipse(cx, cy, r, r * 1.08), outline, warm if i % 3 == 1 else shades, (cx, cy), r)
        g.dot(cx - 2, cy - 2, (255, 230, 255))
        g.dot(cx - 1, cy - 2, (246, 196, 255))
    return g.image()


def mealworm_pixels(size: int, rings: int) -> dict[tuple[int, int], tuple[int, int, int]]:
    """A plump, gently curved mealworm on a size x size grid."""
    k = size / 40
    outline = (92, 62, 36)
    shades = ((214, 186, 142), (232, 210, 168), (246, 230, 196), (255, 246, 224))
    head = ((150, 108, 68), (176, 132, 84), (198, 156, 104), (220, 184, 132))
    ends = ((8, 12), (22, 12), (32, 28)) if size >= 40 else ((9, 13), (22, 13), (30, 27))
    spine = _curve(tuple((x * k, y * k) for x, y in ends), 80)

    def radius(t):
        plump = 1.0 if size >= 40 else 1.2
        return k * plump * (4.6 + 3.4 * math.sin(math.pi * (0.15 + 0.72 * t)) ** 0.8)

    def frame(t):
        i = min(len(spine) - 2, int(t * (len(spine) - 1)))
        _, x, y = spine[i]
        _, nx, ny = spine[i + 1]
        length = math.hypot(nx - x, ny - y)
        return x, y, (nx - x) / length, (ny - y) / length

    body = {}
    for py in range(size):
        for px in range(size):
            best = None
            for t, x, y in spine:
                r = radius(t)
                d = math.hypot(px + 0.5 - x, py + 0.5 - y)
                if d <= r and (best is None or d / r < best[0]):
                    best = (d / r, t, px + 0.5 - x, py + 0.5 - y, r)
            if best:
                body[(px, py)] = best

    pixels = {}

    for (px, py), (_, t, ox, oy, r) in body.items():
        if any(n not in body for n in ((px + 1, py), (px - 1, py), (px, py + 1), (px, py - 1))):
            pixels[(px, py)] = outline
            continue
        _, _, ux, uy = frame(t)
        side = (ox * -uy + oy * ux) / r
        level = 3 if side < -0.4 else 2 if side < 0.1 else 1 if side < 0.55 else 0
        pixels[(px, py)] = (head if t < 0.12 else shades)[level]

    for n in range(rings):
        t = 0.13 + n * (0.72 / max(1, rings - 1))
        x, y, ux, uy = frame(t)
        r = radius(t)
        steps = int(r * 3)
        for step in range(-steps, steps + 1):
            off = step / 3
            cell = (int(x - uy * off), int(y + ux * off))
            if cell in body and pixels[cell] != outline:
                pixels[cell] = (168, 124, 78)
    return pixels


def _mealworms() -> Image.Image:
    g = _Grid()
    g.pixels = mealworm_pixels(GRID, 5)
    return g.image()


_DRAWERS = {"peanuts": _peanuts, "grapes": _grapes, "mealworms": _mealworms}


def draw_big_food(food: str) -> Image.Image:
    return _DRAWERS[food]()
