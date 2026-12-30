"""CRFD-65: darker cabinet, cooler mealworm, darker win fills."""

from __future__ import annotations

import os
import sys
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from big_foods import mealworm_pixels  # noqa: E402
from mocks.display import MockDisplay  # noqa: E402
from slot_game.renderer import LINE_COLORS  # noqa: E402

STOCK = {"peanuts": 5, "blueberries": 5, "grapes": 5, "mealworms": 4}
IDLE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["mealworms", "peanuts", "blueberries"],
    ["grapes", "mealworms", "peanuts"],
]
WIN_GRID = [
    ["blueberries", "grapes", "mealworms"],
    ["peanuts", "peanuts", "peanuts"],
    ["grapes", "mealworms", "blueberries"],
]
WIN_LINES = [
    {"kind": "row", "index": 1, "food": "peanuts", "cells": [[1, 0], [1, 1], [1, 2]]},
]
OLD_FILLS = (
    (214, 176, 58),
    (64, 140, 196),
    (255, 180, 215),
    (170, 240, 180),
    (255, 205, 150),
    (210, 185, 255),
)
PEANUT_BROWNS = {
    (170, 78, 16),
    (208, 112, 24),
    (236, 150, 40),
    (252, 188, 76),
    (190, 92, 18),
    (226, 130, 30),
    (250, 170, 52),
    (255, 208, 100),
}


def _luma(color) -> float:
    r, g, b = color
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    display = MockDisplay()
    try:
        display.show_idle(IDLE_GRID, STOCK, False)
        check("idle draws", bool(display.snapshot_hash()))
        display.show_spin({"grid": IDLE_GRID, "offsets": [0.2, 0.4, 0.1], "spinning": [True, True, False]})
        check("spin draws", bool(display.snapshot_hash()))
        display.show_win(WIN_GRID, WIN_LINES)
        check("win draws", bool(display.snapshot_hash()))
    finally:
        display.close()

    pixels = mealworm_pixels(40, 5)
    colors = set(pixels.values())
    check("mealworm is not peanut brown", colors.isdisjoint(PEANUT_BROWNS), str(colors & PEANUT_BROWNS))
    olive = [c for c in colors if c[1] >= c[0] - 8 and c[1] > 140]
    check("mealworm has olive or ivory", bool(olive), str(sorted(colors)[:8]))
    amber = [c for c in colors if c[0] > 140 and c[1] < 160 and c[2] < 70]
    check("mealworm has amber head", bool(amber), str(sorted(colors)[:8]))

    for i, pair in enumerate(LINE_COLORS):
        fill = pair[1]
        check(
            f"win fill {i} darker",
            _luma(fill) < _luma(OLD_FILLS[i]),
            f"{fill} vs {OLD_FILLS[i]}",
        )

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
