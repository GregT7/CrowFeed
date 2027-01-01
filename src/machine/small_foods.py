"""20x20 food icons drawn for the stock counts, with a white outline."""

from __future__ import annotations

from PIL import Image

from big_foods import mealworm_pixels

SIZE = 20


class _Canvas:
    def __init__(self):
        self.pixels: dict[tuple[int, int], tuple[int, int, int]] = {}

    def shape(self, inside, outline, dark, mid, light, highlight=None):
        cells = {(x, y) for y in range(SIZE) for x in range(SIZE) if inside(x + 0.5, y + 0.5)}
        # Trim one-pixel nubs so the outline stays smooth.
        cells = {
            (x, y)
            for x, y in cells
            if sum(n in cells for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))) > 1
        }
        if not cells:
            return
        xs = [x for x, _ in cells]
        ys = [y for _, y in cells]
        left, right, top, bottom = min(xs), max(xs), min(ys), max(ys)
        width = max(1, right - left)
        height = max(1, bottom - top)
        for x, y in cells:
            edge = any(n not in cells for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)))
            if edge:
                self.pixels[(x, y)] = outline
                continue
            shade = ((x - left) / width + (y - top) / height) / 2
            color = light if shade < 0.32 else mid if shade < 0.62 else dark
            self.pixels[(x, y)] = color
        if highlight:
            hx = left + max(1, width // 3)
            hy = top + max(1, height // 3)
            if self.pixels.get((hx, hy)) not in (None, outline):
                self.pixels[(hx, hy)] = highlight

    def dot(self, x, y, color):
        self.pixels[(x, y)] = color

    def image(self) -> Image.Image:
        image = Image.new("RGBA", (SIZE + 2, SIZE + 2), (0, 0, 0, 0))
        cells = {(x, y): c for (x, y), c in self.pixels.items() if 0 <= x < SIZE and 0 <= y < SIZE}
        for x, y in cells:
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    if (x + dx, y + dy) not in cells:
                        image.putpixel((x + dx + 1, y + dy + 1), (255, 255, 255, 255))
        for (x, y), color in cells.items():
            image.putpixel((x + 1, y + 1), (*color, 255))
        return image


def _ellipse(cx, cy, rx, ry):
    return lambda x, y: ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1


def _union(*parts):
    return lambda x, y: any(part(x, y) for part in parts)


def _peanuts() -> Image.Image:
    c = _Canvas()
    colors = ((96, 40, 8), (214, 116, 24), (246, 162, 44), (255, 208, 100), (255, 246, 200))
    c.shape(_union(_ellipse(14, 5, 4.6, 4.4), _ellipse(13.5, 9.5, 2.4, 3), _ellipse(13, 14, 5, 4.8)), *colors)
    c.shape(_union(_ellipse(6, 7, 4.6, 4.4), _ellipse(6.5, 11.5, 2.4, 3), _ellipse(7, 15.5, 5, 4.4)), *colors)
    for x, y in ((6, 8), (7, 16), (15, 5), (15, 14)):
        c.dot(x, y, colors[1])
    return c.image()


def _stamp(c: _Canvas, left, top, rows, palette):
    for dy, row in enumerate(rows):
        for dx, key in enumerate(row):
            if key != ".":
                c.dot(left + dx, top + dy, palette[key])


def _blueberries() -> Image.Image:
    c = _Canvas()
    palette = {
        "o": (24, 56, 140),
        "d": (48, 112, 230),
        "m": (78, 156, 255),
        "l": (140, 196, 255),
        "h": (230, 242, 255),
        "k": (36, 84, 180),
    }
    berry = (
        "...oooo...",
        ".oolllloo.",
        ".olhlkkmo.",
        "olhllkmmmo",
        "olllmmmmmo",
        "ollmmmmmdo",
        "olmmmmmmdo",
        ".ommmmmdo.",
        ".ooddddoo.",
        "...oooo...",
    )
    for left, top in ((5, 1), (1, 8), (9, 8)):
        _stamp(c, left, top, berry, palette)
    return c.image()


def _grapes() -> Image.Image:
    c = _Canvas()
    palette = {
        "o": (46, 8, 70),
        "H": (255, 230, 255),
        "l": (220, 136, 255),
        "m": (176, 64, 238),
        "d": (128, 30, 190),
        "G": (12, 66, 26),
        "L": (176, 246, 70),
        "v": (84, 216, 46),
        "g": (34, 170, 52),
        "s": (150, 88, 30),
        "S": (96, 50, 16),
    }
    leaf = (
        "GGG......",
        "GLLGGG...",
        "GLLLLLGG.",
        ".GvvvLLLG",
        "..GvvvvvG",
        "...GGGGG.",
    )
    stem = (
        "...ss",
        "..sS.",
        ".sS..",
        ".sS..",
        ".sS..",
        ".sS..",
        ".sS..",
    )
    _stamp(c, 9, 0, stem, palette)
    _stamp(c, 1, 0, leaf, palette)
    c.dot(10, 4, palette["s"])
    berry = (
        ".ooo.",
        "oHlmo",
        "olmmo",
        "ommdo",
        ".ooo.",
    )
    for left, top in ((8, 15), (5, 12), (10, 12), (3, 9), (8, 9), (12, 9), (5, 6), (10, 6)):
        _stamp(c, left, top, berry, palette)
    return c.image()


def _mealworms() -> Image.Image:
    c = _Canvas()
    c.pixels = mealworm_pixels(SIZE, 4)
    return c.image()


_DRAWERS = {
    "peanuts": _peanuts,
    "blueberries": _blueberries,
    "grapes": _grapes,
    "mealworms": _mealworms,
}


def _blank() -> Image.Image:
    image = Image.new("RGBA", (SIZE + 2, SIZE + 2), (0, 0, 0, 0))
    pixels = image.load()
    dark = (28, 22, 20, 255)
    rim = (168, 112, 36, 255)
    dash = (92, 70, 42, 255)
    white = (255, 255, 255, 255)
    for y in range(2, 20):
        for x in range(2, 20):
            edge = x in (2, 19) or y in (2, 19)
            pixels[x + 1, y + 1] = white if edge else dark
    for y in range(4, 18):
        for x in range(4, 18):
            if x in (4, 17) or y in (4, 17):
                pixels[x + 1, y + 1] = rim
    for x in range(8, 14):
        pixels[x + 1, 11] = dash
        pixels[x + 1, 12] = dash
    return image


def draw_small_food(food: str) -> Image.Image:
    if food == "blank":
        return _blank()
    return _DRAWERS[food]()
