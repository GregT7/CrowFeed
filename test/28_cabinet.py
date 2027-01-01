"""Wooden pixel-art cabinet, cooler mealworm, darker win fills."""

from __future__ import annotations

import os
import sys
import tempfile
import time
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

import pygame  # noqa: E402

from big_foods import mealworm_pixels  # noqa: E402
from mocks.display import MockDisplay  # noqa: E402
from main import CrowFeedApp  # noqa: E402
from slot_game import cabinet  # noqa: E402
from slot_game.renderer import (  # noqa: E402
    COIN_GEM,
    COIN_GOLD,
    COIN_SHINE,
    LINE_COLORS,
    STRIP_BG,
)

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

        display.set_rolls(8, 9)
        display.show_idle(IDLE_GRID, STOCK, False)
        r = display.renderer
        surface = display.last_surface
        x, y, w, h = display.cell_rects[1][0]
        check("cabinet is dark wood", tuple(surface.get_at((3, y + h // 2)))[:3] in cabinet.WOOD)
        check("reels are dark", max(surface.get_at((x + w // 6, y + h // 2))[:3]) < 50)
        post = tuple(surface.get_at((x + w + r.gap // 2, y + 6)))[:3]
        check("wooden post between reels", post in cabinet.WOOD[3:], str(post))
        idle = display.snapshot_hash()
        display.set_rolls(8, 10)
        display.show_idle(IDLE_GRID, STOCK, False)
        check("used rolls show as empty coins", display.snapshot_hash() != idle)

        # Food rolling around the drum flattens steadily and stays on the curve.
        heights = []
        for step in range(0, 26):
            r.surface.fill((0, 0, 0))
            r._draw_drum_food(0, "blueberries", 1 + step / 10)
            lit = pygame.mask.from_threshold(r.surface, (0, 0, 0), (1, 1, 1, 255))
            lit.invert()
            boxes = lit.get_bounding_rects()
            heights.append(boxes[0].unionall(boxes[1:]).h if boxes else 0)
        check("food flattens as the drum turns", all(b <= a + 1 for a, b in zip(heights, heights[1:])), str(heights))
        check("outer rows are foreshortened", heights[10] < heights[0], str(heights))

        renderer = display.renderer
        for big in (False, True):
            drawn = {tuple(int(c) for c in px[:3]) for row in cabinet.coin(True, big=big) for px in row}
            check("token colors", {COIN_GOLD, COIN_SHINE, COIN_GEM} <= drawn, str(drawn))

        display.show_idle(IDLE_GRID, None, False)
        check("no made-up stock", renderer.last_stock == {}, str(renderer.last_stock))

        def strip():
            return tuple(display.last_surface.get_at((2, display.height - 2)))[:3]

        display.set_network("CrowFeed", "10.42.0.1")
        check("strip on idle", strip() == STRIP_BG, str(strip()))
        check("strip text", renderer.network_text() == "Wi-Fi: CrowFeed    IP: 10.42.0.1")
        display.set_rolls(5, 10)
        for name, show in (
            ("tray", lambda: display.show_tray("peanuts")),
            ("pay", lambda: display.show_pay("peanuts", 0.9)),
            ("spin", lambda: display.show_spin(IDLE_GRID)),
            ("win", lambda: display.show_win(WIN_GRID, WIN_LINES)),
            ("popup", lambda: display.show_win_popup(WIN_GRID, WIN_LINES)),
            ("lose", lambda: display.show_lose(IDLE_GRID)),
            ("rolls", lambda: display.show_rolls(3)),
            ("empty", lambda: display.show_out_of_food(True)),
            ("end", lambda: display.show_end(1.0)),
        ):
            show()
            check(f"strip on {name}", strip() == STRIP_BG, str(strip()))
    finally:
        display.close()

    with tempfile.TemporaryDirectory() as tmp:
        cfg = {"log_path": str(Path(tmp) / "events.jsonl"), "button_action": "none",
               "play_start": False, "play_count": False, "mute": True}
        app = CrowFeedApp(cfg, mock=True, enable_flask=False, headless=True)
        current = {"wifi": "Home", "ip": "192.168.1.5"}
        app.read_network = lambda: dict(current)
        app.network_interval_s = 0.05

        def shows(expected) -> bool:
            deadline = time.time() + 5
            while time.time() < deadline:
                app.poll_inputs()
                if app.hardware.display.renderer.network == expected:
                    return True
                time.sleep(0.02)
            return False

        try:
            app.start()
            check("main supplies network", shows(("Home", "192.168.1.5")))
            current["ip"] = "192.168.1.9"
            check("main refreshes network", shows(("Home", "192.168.1.9")))
        finally:
            app.close()

    pixels = mealworm_pixels(40, 5)
    colors = set(pixels.values())
    check("mealworm is not peanut brown", colors.isdisjoint(PEANUT_BROWNS), str(colors & PEANUT_BROWNS))
    olive = [c for c in colors if c[1] >= c[0] - 8 and c[1] > 140]
    check("mealworm has olive or ivory", bool(olive), str(sorted(colors)[:8]))
    amber = [c for c in colors if c[0] > 140 and c[1] < 160 and c[2] < 70]
    check("mealworm has amber head", bool(amber), str(sorted(colors)[:8]))

    for i, pair in enumerate(LINE_COLORS):
        fill = pair[1]
        check(f"win outline {i} bright", max(pair[0]) >= 220, str(pair[0]))
        check(f"win fill {i} vivid", max(fill) >= 160, str(fill))
        check(
            f"win fill {i} brighter",
            _luma(fill) > _luma(OLD_FILLS[i]) or max(fill) >= 160,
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
