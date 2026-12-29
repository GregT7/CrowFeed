#!/usr/bin/env python3
"""Display bench test: idle/spin/win/lose/out-of-food, 3x3, win rectangles, idle still."""

from __future__ import annotations

import os
import sys
import time
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from mocks.display import MockDisplay  # noqa: E402
from slot_game.reels import ReelMotion, spin_tick_times  # noqa: E402

STOCK = {"peanuts": 5, "blueberries": 5, "grapes": 5, "mealworms": 4}
IDLE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["mealworms", "peanuts", "blueberries"],
    ["grapes", "mealworms", "peanuts"],
]
ROW_WIN_GRID = [
    ["blueberries", "grapes", "mealworms"],
    ["peanuts", "peanuts", "peanuts"],
    ["grapes", "mealworms", "blueberries"],
]
ROW_WIN_LINES = [
    {"kind": "row", "index": 1, "food": "peanuts", "cells": [[1, 0], [1, 1], [1, 2]]},
]
TWO_LINE_GRID = [
    ["peanuts", "peanuts", "peanuts"],
    ["blueberries", "mealworms", "grapes"],
    ["mealworms", "blueberries", "grapes"],
]
TWO_LINE_WINS = [
    {"kind": "row", "index": 0, "food": "peanuts", "cells": [[0, 0], [0, 1], [0, 2]]},
    {"kind": "col", "index": 2, "food": "grapes", "cells": [[0, 2], [1, 2], [2, 2]]},
]
LOSE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["blueberries", "grapes", "peanuts"],
    ["grapes", "peanuts", "mealworms"],
]


def _fail(message: str) -> None:
    print(f"FAIL: {message}")
    raise SystemExit(1)


def _contains(rect, point) -> bool:
    x, y, w, h = rect
    px, py = point
    return x <= px <= x + w and y <= py <= y + h


def _check_3x3(display) -> None:
    cells = display.cell_rects
    if len(cells) != 3 or any(len(row) != 3 for row in cells):
        _fail(f"expected 3x3 cell layout, got {cells!r}")
    grid = display.last_grid
    if grid is None or len(grid) != 3 or any(len(row) != 3 for row in grid):
        _fail(f"last_grid is not 3x3: {grid!r}")
    surface = display.last_surface
    if surface.get_width() != 1024 or surface.get_height() != 600:
        _fail(f"display size {surface.get_size()} is not 1024x600")


def _check_line_rect(display, line, winning_cells, non_winning_cells) -> None:
    rects = display.last_win_rects
    match = None
    for rect in rects:
        if all(_contains(rect, display.cell_center(r, c)) for r, c in winning_cells):
            match = rect
            break
    if match is None:
        _fail(f"no continuous rectangle enclosed winning cells {winning_cells}")
    for row, col in non_winning_cells:
        if _contains(match, display.cell_center(row, col)):
            _fail(
                f"non-winning cell {(row, col)} was enclosed by the {line['kind']} "
                f"{line['index']} win rectangle {match}"
            )


def _check_reel_motion() -> None:
    """Reels roll one way, without jumps, from the old symbols to the result."""
    before = ["peanuts", "mealworms", "grapes"]
    result = ["blueberries", "grapes", "peanuts"]
    for duration in (0.04, 4.0, 7.0, 9.0, 11.0):
        reel = ReelMotion(before, result, duration)
        if reel.symbols[:3] != result or reel.symbols[reel.travel :] != before:
            _fail(f"{duration}s reel strip does not run from {before} to {result}")
        steps = 2000
        pos = [reel.position(duration * i / steps) for i in range(steps + 1)]
        moves = [b - a for a, b in zip(pos, pos[1:])]
        if pos[0] != 0.0 or pos[-1] != reel.travel:
            _fail(f"{duration}s reel ran {pos[0]}..{pos[-1]}, expected 0..{reel.travel}")
        peak = reel.speed * duration / steps
        if min(moves) < -1e-9 or max(moves) > peak * 1.01:
            _fail(f"{duration}s reel reversed or jumped")
        if moves[0] > peak * 0.05 or moves[-1] > peak * 0.05:
            _fail(f"{duration}s reel did not start and stop from a standstill")
        slowing = moves[-int(steps * reel.down / duration) + 2 :]
        drops = [a - b for a, b in zip(slowing, slowing[1:])]
        if max(drops) - min(drops) > 0.01 * max(drops):
            _fail(f"{duration}s reel changed its deceleration rate while stopping")
    in_stock = ("blueberries", "grapes")
    reel = ReelMotion(before, ["grapes", "grapes", "blueberries"], 11.0, foods=in_stock)
    if not set(reel.symbols[: reel.travel]) <= set(in_stock):
        _fail("an out-of-stock food rolled past on the reel")


def _check_ticks() -> None:
    """One tick per food rolling into place on the last reel, slowing into its stop."""
    ticks = spin_tick_times([7000, 9000, 11000])
    reel = ReelMotion(["grapes"] * 3, ["peanuts"] * 3, 11.0)
    if len(ticks) != reel.travel - 1:
        _fail(f"expected {reel.travel - 1} ticks before the landing, got {len(ticks)}")
    if any(abs(reel.position(t) - cell) > 0.001 for cell, t in enumerate(ticks, 1)):
        _fail("ticks do not line up with foods on the last reel")
    slowing = [t for t in ticks if t > reel.duration - reel.down] + [reel.duration]
    gaps = [b - a for a, b in zip(slowing, slowing[1:])]
    if len(gaps) < 4 or any(b <= a for a, b in zip(gaps, gaps[1:])):
        _fail(f"ticks do not slow down into the last stop: {gaps}")


def main() -> int:
    _check_ticks()
    _check_reel_motion()
    display = MockDisplay(headless=True)
    hashes = {}
    try:
        display.show_idle(IDLE_GRID, STOCK, False)
        _check_3x3(display)
        if display.last_state != "idle":
            _fail(f"idle state was {display.last_state!r}")
        hashes["idle"] = display.snapshot_hash()
        time.sleep(0.25)
        idle_again = display.snapshot_hash()
        display.show_idle(IDLE_GRID, STOCK, False)
        idle_rerender = display.snapshot_hash()
        if idle_again != hashes["idle"] or idle_rerender != hashes["idle"]:
            _fail("idle columns animated; idle snapshots were not identical")

        display.show_spin(
            {
                "grid": IDLE_GRID,
                "offsets": [0.2, 0.45, 0.7],
                "spinning": [True, True, True],
            }
        )
        _check_3x3(display)
        if display.last_state != "spin":
            _fail(f"spin state was {display.last_state!r}")
        hashes["spin"] = display.snapshot_hash()

        display.show_win(ROW_WIN_GRID, ROW_WIN_LINES)
        _check_3x3(display)
        if display.last_state != "win":
            _fail(f"win state was {display.last_state!r}")
        if len(display.last_win_rects) != 1:
            _fail(f"row win should draw 1 rectangle, got {display.last_win_rects!r}")
        _check_line_rect(
            display,
            ROW_WIN_LINES[0],
            [(1, 0), (1, 1), (1, 2)],
            [(0, 0), (0, 1), (0, 2), (2, 0), (2, 1), (2, 2)],
        )
        hashes["win"] = display.snapshot_hash()

        if display.renderer.last_popup_rects:
            _fail("popup appeared together with the highlight")
        display.show_win_popup(ROW_WIN_GRID, ROW_WIN_LINES)
        hashes["win_popup"] = display.snapshot_hash()
        popups = display.renderer.last_popup_rects
        if len(popups) != 1:
            _fail(f"one winning food should show 1 popup square, got {popups!r}")
        x, y, w, h = popups[0]
        if w != h or (2 * x + w, 2 * y + h) != (1024, 600):
            _fail(f"popup {popups[0]} is not a square centered on the screen")

        display.show_win(TWO_LINE_GRID, TWO_LINE_WINS)
        if len(display.last_win_rects) != 2:
            _fail(f"two-line win should draw 2 rectangles, got {display.last_win_rects!r}")
        _check_line_rect(
            display,
            TWO_LINE_WINS[0],
            [(0, 0), (0, 1), (0, 2)],
            [(1, 0), (1, 1), (2, 0), (2, 1)],
        )
        _check_line_rect(
            display,
            TWO_LINE_WINS[1],
            [(0, 2), (1, 2), (2, 2)],
            [(0, 0), (0, 1), (1, 0), (1, 1), (2, 0), (2, 1)],
        )

        # Each line has its own color, on the highlight and on its popup square.
        def edge(rect):
            return tuple(display.last_surface.get_at((rect[0] + 3, rect[1] + rect[3] - 4)))

        line_edges = [edge(rect) for rect in display.last_win_rects]
        display.show_win_popup(TWO_LINE_GRID, TWO_LINE_WINS)
        popup_edges = [edge(rect) for rect in display.renderer.last_popup_rects]
        if len(set(line_edges)) != 2 or popup_edges != line_edges:
            _fail(f"line colors {line_edges} and popup colors {popup_edges} should match and differ per line")

        same_food = [["grapes"] * 3, ["grapes"] * 3, ["peanuts", "mealworms", "peanuts"]]
        display.show_win_popup(same_food, [{"kind": "row", "index": i, "food": "grapes"} for i in (0, 1)])
        if len(display.renderer.last_popup_rects) != 2:
            _fail("the same food winning two lines should show 2 popup squares")

        display.show_lose(LOSE_GRID)
        _check_3x3(display)
        if display.last_state != "lose":
            _fail(f"lose state was {display.last_state!r}")
        if display.last_win_rects:
            _fail("lose state drew win rectangles")
        hashes["lose"] = display.snapshot_hash()
        surface = display.last_surface
        for point in ((512, 300), (392, 180), (632, 180), (392, 420), (632, 420)):
            red, green, blue, _alpha = surface.get_at(point)
            if red < 200 or green > 60 or blue > 60:
                _fail(f"lose screen has no centered red X at {point}")
        if max(surface.get_at((90, 300))[:3]) > 100:
            _fail("lose screen background is not darkened")

        display.show_out_of_food(False)
        if display.last_state != "out_of_food":
            _fail(f"out-of-food state was {display.last_state!r}")
        hashes["out_of_food"] = display.snapshot_hash()
        display.show_out_of_food(True)
        emphasized = display.snapshot_hash()
        if emphasized == hashes["out_of_food"]:
            _fail("emphasized out-of-food visual matched the unemphasized frame")

        display.set_rolls(3, 10)
        display.show_idle(IDLE_GRID, STOCK, False)
        hashes["idle_3_rolls"] = display.snapshot_hash()
        display.set_rolls(2, 10)
        display.show_idle(IDLE_GRID, STOCK, False)
        hashes["idle_2_rolls"] = display.snapshot_hash()
        for counted in (1, 2):
            display.show_rolls(counted)
            hashes[f"count_{counted}"] = display.snapshot_hash()
        for total in (0, 1, 7, 20, 21, 500):
            display.set_rolls(total, total)
            display.show_idle(IDLE_GRID, STOCK, False)
            display.show_rolls(total)

        display.set_rolls(10, 10)
        display.show_idle(IDLE_GRID, STOCK, False)
        idle_full = display.snapshot_hash()
        for progress in (0.0, 0.2, 0.7):
            display.show_start(progress, IDLE_GRID, STOCK)
            hashes[f"start_{progress}"] = display.snapshot_hash()
        display.show_start(1.0, IDLE_GRID, STOCK)
        if display.snapshot_hash() != idle_full:
            _fail("start animation does not finish on the idle screen")
        display.show_end(0.0)
        if display.snapshot_hash() != idle_full:
            _fail("end animation does not begin from the screen before it")
        for progress in (0.2, 0.55, 1.0):
            display.show_end(progress)
            hashes[f"end_{progress}"] = display.snapshot_hash()

        distinct = set(hashes.values())
        if len(distinct) != len(hashes):
            _fail(f"states were not visually distinct: {hashes}")
    finally:
        display.close()

    print("PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
