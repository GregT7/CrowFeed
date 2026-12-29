"""Draws every screen of the slot machine at 1024x600."""

from __future__ import annotations

import hashlib
import math
import time
from typing import Any, Optional, Sequence

import pygame

from assets import ensure_assets, food_path, lose_path, out_of_food_path, win_outline_path
from slot_game import timeline
from slot_game.slot import FOODS
from slot_game.timeline import MAX_ROLL_COINS

DISPLAY_WIDTH = 1024
DISPLAY_HEIGHT = 600

BG = (28, 14, 10)
PANEL = (62, 32, 16)
CELL_BG = (248, 236, 210)
CELL_BORDER = (168, 112, 36)
IDLE_ACCENT = (232, 188, 64)
SPIN_ACCENT = (255, 214, 72)
WIN_ACCENT = (255, 214, 48)
LOSE_ACCENT = (196, 164, 112)
EMPTY_ACCENT = (230, 48, 48)
LOSE_RED = (226, 24, 24)
TEXT = (255, 244, 214)
MUTED = (196, 164, 112)
WOOD = (112, 62, 28)
WOOD_DARK = (62, 32, 16)
GOLD = (232, 188, 64)
GOLD_LT = (255, 230, 140)
CREAM = (255, 244, 214)
REEL_BG = (248, 236, 210)
INK = (36, 22, 12)
GLASS = (255, 255, 255)

# One (rectangle, lit cell) color pair per winning line, first line first.
LINE_COLORS = (
    (WIN_ACCENT, (255, 236, 120)),  # gold
    ((0, 150, 255), (150, 215, 255)),  # blue
    ((255, 60, 150), (255, 180, 215)),  # pink
    ((40, 200, 80), (170, 240, 180)),  # green
    ((255, 130, 0), (255, 205, 150)),  # orange
    ((150, 80, 255), (210, 185, 255)),  # purple
)

# Reels are drawn as the front of a drum. The radius is in cell heights, picked
# so rows sit on their normal centers at rest and neighbors stay out of sight.
DRUM_RADIUS = 1.9
DRUM_ROW_ANGLE = math.asin(1.0 / DRUM_RADIUS)

DEFAULT_IDLE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["mealworms", "peanuts", "blueberries"],
    ["grapes", "mealworms", "peanuts"],
]


def as_grid(grid) -> list[list[str]]:
    if grid is None:
        return [row[:] for row in DEFAULT_IDLE_GRID]
    rows = [list(row) for row in grid]
    if len(rows) != 3 or any(len(row) != 3 for row in rows):
        raise ValueError("grid must be 3x3 grid[row][col]")
    out = []
    for row in rows:
        copied = []
        for symbol in row:
            name = str(symbol)
            copied.append(name if name in FOODS else FOODS[0])
        out.append(copied)
    return out


def _as_stock(stock) -> dict[str, int]:
    if stock is None:
        return {food: 5 for food in FOODS}
    if hasattr(stock, "remaining") and callable(stock.remaining):
        stock = stock.remaining()
    if isinstance(stock, dict):
        return {food: int(stock.get(food, 0)) for food in FOODS}
    if isinstance(stock, (list, tuple)) and len(stock) == 4:
        return {food: int(stock[i]) for i, food in enumerate(FOODS)}
    return {food: 5 for food in FOODS}


def _normalize_win_line(line: Any) -> dict:
    if isinstance(line, dict):
        kind = str(line.get("kind", "row"))
        index = int(line.get("index", 0))
        food = str(line.get("food", FOODS[0]))
        cells = line.get("cells")
        if not cells:
            if kind == "col":
                cells = [[0, index], [1, index], [2, index]]
            else:
                cells = [[index, 0], [index, 1], [index, 2]]
        cells = [[int(r), int(c)] for r, c in cells]
        return {"kind": kind, "index": index, "food": food, "cells": cells}
    raise ValueError(f"winning line must be a dict, got {type(line)!r}")


def parse_spin_frame(frame_state) -> dict:
    """Accept a 3x3 grid or a dict with grid/offsets/spinning columns."""
    if frame_state is None:
        return {
            "grid": [row[:] for row in DEFAULT_IDLE_GRID],
            "offsets": [0.35, 0.55, 0.2],
            "spinning": [True, True, True],
        }
    if isinstance(frame_state, (list, tuple)):
        return {
            "grid": as_grid(frame_state),
            "offsets": [0.35, 0.55, 0.2],
            "spinning": [True, True, True],
        }
    if not isinstance(frame_state, dict):
        grid = getattr(frame_state, "grid", None)
        offsets = getattr(frame_state, "offsets", None)
        spinning = getattr(frame_state, "spinning", getattr(frame_state, "spinning_columns", None))
        frame_state = {"grid": grid, "offsets": offsets, "spinning": spinning}

    grid = frame_state.get("grid")
    columns = frame_state.get("columns")
    offsets = frame_state.get("offsets", frame_state.get("column_offsets"))
    spinning = frame_state.get("spinning", frame_state.get("spinning_columns"))

    if columns and grid is None:
        built = [[FOODS[0] for _ in range(3)] for _ in range(3)]
        col_offsets = []
        col_spin = []
        for col_index, column in enumerate(list(columns)[:3]):
            if isinstance(column, dict):
                symbols = list(column.get("symbols") or column.get("cells") or [])
                col_offsets.append(float(column.get("offset", 0.0)))
                col_spin.append(bool(column.get("spinning", True)))
            else:
                symbols = list(column)
                col_offsets.append(0.0)
                col_spin.append(True)
            for row in range(3):
                if row < len(symbols):
                    built[row][col_index] = str(symbols[row])
        grid = built
        if offsets is None:
            offsets = col_offsets
        if spinning is None:
            spinning = col_spin

    parsed_offsets = [0.0, 0.0, 0.0]
    if offsets is not None:
        for i, value in enumerate(list(offsets)[:3]):
            parsed_offsets[i] = float(value) % 1.0
    elif any(True for _ in (spinning or [True, True, True])):
        # Caller did not supply offsets; use a time-based vertical phase so
        # repeated show_spin calls still animate columns.
        phase = (time.monotonic() * 6.0) % 1.0
        parsed_offsets = [phase, (phase + 0.33) % 1.0, (phase + 0.66) % 1.0]

    parsed_spin = [True, True, True]
    if spinning is not None:
        for i, value in enumerate(list(spinning)[:3]):
            parsed_spin[i] = bool(value)
            if not parsed_spin[i]:
                parsed_offsets[i] = 0.0

    return {
        "grid": as_grid(grid),
        "offsets": parsed_offsets,
        "spinning": parsed_spin,
    }


class SlotRenderer:
    """Draws a 3-reel slot cabinet onto an offscreen 1024x600 surface."""

    def __init__(self, width: int = DISPLAY_WIDTH, height: int = DISPLAY_HEIGHT):
        ensure_assets()
        self.pygame = pygame
        self.width = int(width)
        self.height = int(height)
        self.surface = self.pygame.Surface((self.width, self.height))
        self.last_state = None
        self.last_grid = None
        self.last_winning_lines: list[dict] = []
        self.last_win_rects: list[tuple[int, int, int, int]] = []
        self.last_popup_rects: list[tuple[int, int, int, int]] = []
        self.last_stock = {food: 5 for food in FOODS}
        self.last_stopped = False
        self.last_emphasize = False
        self.rolls = None  # (left, total), or None to leave the counter off
        self._scene = None
        self.last_spin_offsets = [0.0, 0.0, 0.0]
        self._images = {}
        self._spin_background = None
        self._spin_background_key = None
        self._layout()
        self._load_images()
        self._backboard = self._make_boards(1)
        self._shutter = self._make_boards(2)

    def _layout(self) -> None:
        self.header_h = 78
        self.footer_h = 86
        usable_h = self.height - self.header_h - self.footer_h - 16
        usable_w = self.width - 120
        gap = 18
        cell_w = (usable_w - 2 * gap) // 3
        cell_h = usable_h // 3
        self.cell_w = int(cell_w)
        self.cell_h = int(cell_h)
        self.cell_size = min(self.cell_w, self.cell_h)
        self.gap = gap
        grid_w = 3 * self.cell_w + 2 * self.gap
        grid_h = 3 * self.cell_h
        self.grid_left = (self.width - grid_w) // 2
        self.grid_top = self.header_h + 8 + (usable_h - grid_h) // 2
        self.cell_rects: list[list[tuple[int, int, int, int]]] = []
        for row in range(3):
            row_rects = []
            for col in range(3):
                x = self.grid_left + col * (self.cell_w + self.gap)
                y = self.grid_top + row * self.cell_h
                row_rects.append((x, y, self.cell_w, self.cell_h))
            self.cell_rects.append(row_rects)

    def _load_images(self) -> None:
        pygame = self.pygame
        size = min(self.cell_w, self.cell_h) - 18
        for food in FOODS:
            image = pygame.image.load(str(food_path(food))).convert_alpha()
            self._images[food] = pygame.transform.scale(image, (size, size))
        outline = pygame.image.load(str(win_outline_path())).convert_alpha()
        self._images["win_outline"] = outline
        lose = pygame.image.load(str(lose_path())).convert_alpha()
        self._images["lose"] = pygame.transform.scale(lose, (520, 120))
        empty = pygame.image.load(str(out_of_food_path())).convert_alpha()
        self._images["out_of_food"] = pygame.transform.scale(empty, (720, 280))
        self._drum_size = size
        self._drum_images = {}
        self._art = {}
        for food in FOODS:
            art = pygame.image.load(str(food_path(food))).convert_alpha()
            self._art[food] = art
            # Prescale every squash height so spinning never scales mid-frame.
            self._drum_images[food] = [
                pygame.transform.smoothscale(art, (size, height)) for height in range(1, size + 1)
            ]
        self._drum_shade = self._make_drum_shade()
        self._icons = {
            food: pygame.transform.scale(self._images[food], (42, 42)) for food in FOODS
        }

    def snapshot_hash(self) -> str:
        raw = self.pygame.image.tostring(self.surface, "RGB")
        return hashlib.sha256(raw).hexdigest()

    def cell_center(self, row: int, col: int) -> tuple[int, int]:
        x, y, w, h = self.cell_rects[row][col]
        return x + w // 2, y + h // 2

    def _fill(self, color) -> None:
        self.surface.fill(color)

    def _pixel_text(self, text: str, size: int, color, scale: int = 2):
        pygame = self.pygame
        font = pygame.font.Font(None, max(12, size // scale))
        raw = font.render(text, False, color)
        if scale <= 1:
            return raw
        return pygame.transform.scale(raw, (raw.get_width() * scale, raw.get_height() * scale))

    def _draw_cabinet(self, accent) -> None:
        pygame = self.pygame
        self._fill(WOOD_DARK)
        pygame.draw.rect(self.surface, WOOD, (10, 10, self.width - 20, self.height - 20))
        pygame.draw.rect(self.surface, GOLD, (10, 10, self.width - 20, self.height - 20), width=6)
        pygame.draw.rect(self.surface, GOLD_LT, (18, 18, self.width - 36, self.height - 36), width=2)
        pygame.draw.rect(self.surface, WOOD_DARK, (0, 0, self.width, self.header_h))
        pygame.draw.rect(self.surface, accent, (0, self.header_h - 8, self.width, 8))
        # The bulbs look like small coins, so they give way to the roll counter.
        for i in range(16 if self.rolls is None else 0):
            x = 28 + i * 62
            pygame.draw.circle(self.surface, GOLD if i % 2 == 0 else accent, (x, 18), 6)
            pygame.draw.circle(self.surface, GOLD_LT, (x, 18), 3)

    def _header(self, title: str, accent) -> None:
        self._draw_cabinet(accent)
        label = self._pixel_text(title, 52, CREAM, scale=3)
        self.surface.blit(label, ((self.width - label.get_width()) // 2, 28))
        if self.rolls is not None:
            self._draw_header_rolls(*self.rolls)

    def _draw_coin(self, x: float, y: float, radius: int, lit: bool) -> None:
        """A gold coin for a roll left, or the empty hole of a used one."""
        circle = self.pygame.draw.circle
        center = (int(x), int(y))
        if lit:
            circle(self.surface, INK, center, radius)
            circle(self.surface, GOLD, center, radius * 9 // 10)
            circle(self.surface, GOLD_LT, center, radius * 6 // 10)
        else:
            circle(self.surface, WOOD, center, radius)
            circle(self.surface, INK, center, radius * 8 // 10)

    def _draw_header_rolls(self, left: int, total: int) -> None:
        label = self._pixel_text(f"ROLLS {left}", 40, GOLD_LT, scale=2)
        self.surface.blit(label, (28, 34))
        if total > MAX_ROLL_COINS:
            return
        step = min(36, 350 // max(1, total))
        first = self.width - 28 - step * total + step / 2
        for i in range(total):
            self._draw_coin(first + i * step, 46, step * 4 // 9, i < left)

    def _footer_stock(self, stock: dict[str, int], message: str = "", accent=GOLD) -> None:
        pygame = self.pygame
        top = self.height - self.footer_h
        pygame.draw.rect(self.surface, WOOD_DARK, (0, top, self.width, self.footer_h))
        pygame.draw.rect(self.surface, accent, (0, top, self.width, 6))
        slot_w = self.width // 4
        for i, food in enumerate(FOODS):
            icon = self._icons[food]
            x = i * slot_w + 28
            self.surface.blit(icon, (x, top + 22))
            count = stock.get(food, 0)
            text = self._pixel_text(f"{count}", 36, CREAM if count else EMPTY_ACCENT, scale=2)
            self.surface.blit(text, (x + 50, top + 30))
        if message:
            hint = self._pixel_text(message, 28, accent, scale=2)
            self.surface.blit(hint, ((self.width - hint.get_width()) // 2, top - hint.get_height() - 6))

    def _reel_window(self, col: int):
        pygame = self.pygame
        x = self.cell_rects[0][col][0]
        y = self.grid_top
        return pygame.Rect(x, y, self.cell_w, 3 * self.cell_h)

    def _make_drum_shade(self):
        """Darken toward the top and bottom so the reel reads as round."""
        pygame = self.pygame
        height = 3 * self.cell_h
        shade = pygame.Surface((self.cell_w, height), pygame.SRCALPHA)
        edge = 1.0 - math.sqrt(1.0 - (1.5 / DRUM_RADIUS) ** 2)
        for y in range(height):
            reach = abs((y + 0.5) / self.cell_h - 1.5) / DRUM_RADIUS
            depth = (1.0 - math.sqrt(1.0 - reach**2)) / edge
            shade.fill((20, 10, 6, int(175 * depth**1.4)), (0, y, self.cell_w, 1))
        return shade

    def _draw_drum(self, col: int, symbols: Sequence[str], top: float = 0.0) -> None:
        """Draw one reel. symbols[i] sits at row i + top, and rows may be fractional."""
        pygame = self.pygame
        window = self._reel_window(col)
        center_y = window.y + window.h / 2.0
        radius = DRUM_RADIUS * self.cell_h
        previous = self.surface.get_clip()
        self.surface.set_clip(window)
        self.surface.fill(REEL_BG, window)
        first = math.floor(-top) - 2
        for index in range(first, first + 8):
            seam = (index + top - 1.5) * DRUM_ROW_ANGLE
            if abs(seam) < math.pi / 2:
                y = round(center_y + radius * math.sin(seam))
                pygame.draw.line(self.surface, (214, 190, 150), (window.x, y), (window.right, y), 2)
            self._draw_drum_food(col, symbols[index % len(symbols)], index + top)
        self.surface.blit(self._drum_shade, window.topleft)
        self.surface.set_clip(previous)

    def _draw_drum_food(self, col: int, food: str, row: float) -> None:
        window = self._reel_window(col)
        angle = (row - 1.0) * DRUM_ROW_ANGLE
        if abs(angle) >= math.pi / 2:
            return
        height = max(1, round(self._drum_size * math.cos(angle)))
        x = window.x + (window.w - self._drum_size) // 2
        y = round(window.y + window.h / 2.0 + DRUM_RADIUS * self.cell_h * math.sin(angle) - height / 2.0)
        self.surface.blit(self._drum_images[food][height - 1], (x, y))

    def _draw_reel_frame(self, col: int, spinning: bool) -> None:
        pygame = self.pygame
        window = self._reel_window(col)
        pygame.draw.rect(self.surface, WOOD_DARK, window.inflate(16, 16), width=3)
        pygame.draw.rect(self.surface, GOLD, window.inflate(10, 10), width=5)
        if spinning:
            pygame.draw.rect(self.surface, SPIN_ACCENT, window.inflate(10, 10), width=3)

    def _draw_resting_reels(self, grid: Sequence[Sequence[str]]) -> None:
        for col in range(3):
            self._draw_drum(col, [grid[row][col] for row in range(3)])
            self._draw_reel_frame(col, False)

    def _draw_winning_cells(self, grid, winning_lines: Sequence[dict]) -> None:
        """Light up each winning line in its own color and darken the other cells."""
        pygame = self.pygame
        fills = {}
        for i, line in enumerate(winning_lines):
            for row, col in line["cells"]:
                fills.setdefault((row, col), LINE_COLORS[i % len(LINE_COLORS)][1])
        veil = pygame.Surface((self.cell_w, self.cell_h), pygame.SRCALPHA)
        veil.fill((24, 20, 18, 190))
        for row in range(3):
            for col in range(3):
                rect = self.cell_rects[row][col]
                if (row, col) in fills:
                    pygame.draw.rect(self.surface, fills[(row, col)], rect)
                    self._draw_drum_food(col, grid[row][col], row)
                else:
                    self.surface.blit(veil, rect[:2])

    def _draw_spin_scene(self, parsed: dict, reels) -> None:
        # Only the reels move, so the cabinet and footer are drawn once and reused.
        key = (tuple(parsed["spinning"]), tuple(self.last_stock.items()), self.rolls)
        if self._spin_background_key != key:
            self._header("SPIN", SPIN_ACCENT)
            self._footer_stock(self.last_stock, accent=SPIN_ACCENT)
            for col in range(3):
                self._draw_reel_frame(col, parsed["spinning"][col])
            self._spin_background = self.surface.copy()
            self._spin_background_key = key
        else:
            self.surface.blit(self._spin_background, (0, 0))
        for col in range(3):
            if reels is not None:
                symbols, top = reels[col]
            else:
                symbols = [parsed["grid"][row][col] for row in range(3)]
                top = parsed["offsets"][col]
            self._draw_drum(col, symbols, top)

    def win_rect_for_line(self, line: dict) -> tuple[int, int, int, int]:
        cells = line["cells"]
        xs = []
        ys = []
        rights = []
        bottoms = []
        for row, col in cells:
            x, y, w, h = self.cell_rects[row][col]
            xs.append(x)
            ys.append(y)
            rights.append(x + w)
            bottoms.append(y + h)
        # No padding, so rectangles on neighboring lines never cover each other.
        left = min(xs)
        top = min(ys)
        return (left, top, max(rights) - left, max(bottoms) - top)

    def _draw_win_rects(self, winning_lines: Sequence[dict]) -> None:
        self.last_win_rects = []
        for i, line in enumerate(winning_lines):
            rect = self.win_rect_for_line(line)
            self.last_win_rects.append(rect)
            self.pygame.draw.rect(self.surface, LINE_COLORS[i % len(LINE_COLORS)][0], rect, width=10)

    def _draw_win_popup(self, winning_lines: Sequence[dict]) -> None:
        """One square per winning line, bordered in that line's color."""
        pygame = self.pygame
        count = len(winning_lines)
        if not count:
            return
        gap = 32
        per_row = min(count, 3)
        rows = (count + per_row - 1) // per_row
        side = min(
            360,
            (self.width - 64 - gap * (per_row - 1)) // per_row,
            (self.height - 64 - gap * (rows - 1)) // rows,
        )
        icon = side * 4 // 5
        top = (self.height - rows * side - (rows - 1) * gap) // 2
        for i, line in enumerate(winning_lines):
            row, col = divmod(i, per_row)
            in_row = min(per_row, count - row * per_row)
            left = (self.width - in_row * side - (in_row - 1) * gap) // 2
            square = pygame.Rect(left + col * (side + gap), top + row * (side + gap), side, side)
            self.last_popup_rects.append(tuple(square))
            pygame.draw.rect(self.surface, CREAM, square)
            pygame.draw.rect(self.surface, LINE_COLORS[i % len(LINE_COLORS)][0], square, width=14)
            image = pygame.transform.scale(self._art[line["food"]], (icon, icon))
            self.surface.blit(image, image.get_rect(center=square.center))

    def render_idle(self, grid, stock, stopped) -> None:
        grid = as_grid(grid)
        stock_map = _as_stock(stock)
        stopped = bool(stopped)
        self.last_state = "out_of_food" if stopped else "idle"
        self.last_grid = grid
        self.last_stock = stock_map
        self.last_stopped = stopped
        self.last_winning_lines = []
        self.last_win_rects = []
        self.last_spin_offsets = [0.0, 0.0, 0.0]
        if stopped:
            self.render_out_of_food(False, grid=grid, stock=stock_map)
            self.last_state = "out_of_food"
            return
        self._header("CROWFEED", IDLE_ACCENT)
        self._draw_resting_reels(grid)
        self._footer_stock(stock_map)

    def render_spin(self, frame_state) -> None:
        parsed = parse_spin_frame(frame_state)
        self.last_state = "spin"
        self.last_grid = parsed["grid"]
        self.last_winning_lines = []
        self.last_win_rects = []
        self.last_spin_offsets = list(parsed["offsets"])
        reels = frame_state.get("reels") if isinstance(frame_state, dict) else None
        self._draw_spin_scene(parsed, reels)

    def render_win(self, grid, winning_lines) -> None:
        grid = as_grid(grid)
        lines = [_normalize_win_line(line) for line in (winning_lines or [])]
        self.last_state = "win"
        self.last_grid = grid
        self.last_winning_lines = lines
        self.last_popup_rects = []
        self._header("WIN", WIN_ACCENT)
        self._draw_resting_reels(grid)
        self._footer_stock(self.last_stock, accent=WIN_ACCENT)
        self._draw_winning_cells(grid, lines)
        self._draw_win_rects(lines)

    def render_win_popup(self, grid, winning_lines) -> None:
        """The highlighted win, darkened, behind a big centered square per winning line."""
        self.render_win(grid, winning_lines)
        self._darken()
        self._draw_win_popup(self.last_winning_lines)

    def render_lose(self, grid) -> None:
        grid = as_grid(grid)
        self.last_state = "lose"
        self.last_grid = grid
        self.last_winning_lines = []
        self.last_win_rects = []
        self._header("NO MATCH", LOSE_ACCENT)
        self._draw_resting_reels(grid)
        self._footer_stock(self.last_stock, accent=LOSE_ACCENT)
        self._darken()
        self._draw_red_x()

    def render_rolls(self, counted: int) -> None:
        """Full-screen count of the rolls left, with the first `counted` coins lit."""
        total = self.rolls[1] if self.rolls else counted
        self.last_state = "rolls"
        self.last_winning_lines = []
        self.last_win_rects = []
        self.surface.blit(self._backboard, (0, 0))
        if total > MAX_ROLL_COINS:
            label = self._pixel_text(str(counted), 400, GOLD_LT, scale=8)
            self.surface.blit(label, label.get_rect(center=(self.width // 2, self.height // 2)))
            return
        per_row = 5 if total <= 10 else 10
        rows = max(1, -(-total // per_row))
        step = min(170, (self.width - 120) // per_row)
        top = 250 - step * (rows - 1) / 2
        for i in range(total):
            row, col = divmod(i, per_row)
            in_row = min(per_row, total - row * per_row)
            x = self.width / 2 + (col - (in_row - 1) / 2) * step
            self._draw_coin(x, top + row * step, step * 2 // 5, i < counted)
        label = self._pixel_text(str(counted), 150, GOLD_LT, scale=5)
        self.surface.blit(label, label.get_rect(center=(self.width // 2, 505)))

    def _make_boards(self, panels: int):
        """A full screen of wooden planks, split into gold-framed panels."""
        pygame = self.pygame
        boards = pygame.Surface((self.width, self.height))
        boards.fill(WOOD_DARK)
        for y in range(0, self.height, 50):
            pygame.draw.rect(boards, (74, 39, 20), (0, y + 3, self.width, 44))
        panel_w = self.width // panels
        for i in range(panels):
            pygame.draw.rect(boards, GOLD, (i * panel_w, 0, panel_w, self.height), width=6)
        return boards

    def _draw_shutters(self, opened: float, food_scales: Sequence[float]) -> None:
        """Draw the shutters over the scene, with two foods riding on each half."""
        half = self.width // 2
        slide = round(half * opened)
        self.surface.blit(self._scene, (0, 0))
        self.surface.blit(self._shutter, (-slide, 0), (0, 0, half, self.height))
        self.surface.blit(self._shutter, (half + slide, 0), (half, 0, half, self.height))
        for i, food in enumerate(FOODS):
            size = round(200 * food_scales[i])
            if size <= 0:
                continue
            image = self.pygame.transform.scale(self._art[food], (size, size))
            x = self.width * (2 * i + 1) // 8 + (slide if i >= 2 else -slide)
            self.surface.blit(image, image.get_rect(center=(x, self.height // 2)))

    @staticmethod
    def _ease(value: float) -> float:
        value = max(0.0, min(1.0, value))
        return value * value * (3.0 - 2.0 * value)

    @staticmethod
    def _pop(value: float) -> float:
        """Grow from 0 to 1, going slightly past full size on the way."""
        back = max(0.0, min(1.0, value)) - 1.0
        return 1.0 + 2.7 * back**3 + 1.7 * back**2

    def render_start(self, progress: float, grid, stock) -> None:
        """Foods pop up one by one on closed shutters, which then open on the reels."""
        if self.last_state != "start":
            self.render_idle(grid, stock, False)
            self._scene = self.surface.copy()
            self.last_state = "start"
        t = progress * timeline.START_S
        scales = [self._pop((t - timeline.FOOD_GAP_S * i) / timeline.FOOD_POP_S) for i in range(4)]
        self._draw_shutters(self._ease((t - timeline.START_OPEN_S) / timeline.SHUTTER_S), scales)

    def render_end(self, progress: float) -> None:
        """Shutters close, the foods leave one by one, and the lights go down."""
        if self.last_state != "end":
            self._scene = self.surface.copy()
            self.last_state = "end"
            self.last_winning_lines = []
            self.last_win_rects = []
        t = progress * timeline.END_S
        leaving = t - timeline.END_FOODS_S
        scales = [self._pop(1.0 - (leaving - timeline.FOOD_GAP_S * i) / timeline.FOOD_POP_S) for i in range(4)]
        self._draw_shutters(1.0 - self._ease((t - timeline.END_CLOSE_S) / timeline.SHUTTER_S), scales)
        dim = self._ease((t - timeline.END_DIM_S) / timeline.END_DIM_FOR_S)
        if dim > 0.0:
            veil = self.pygame.Surface((self.width, self.height), self.pygame.SRCALPHA)
            veil.fill((0, 0, 0, int(170 * dim)))
            self.surface.blit(veil, (0, 0))
            label = self._pixel_text("GAME OVER", 90, MUTED, scale=5)
            label.set_alpha(int(255 * dim))
            self.surface.blit(label, label.get_rect(center=(self.width // 2, self.height // 2)))

    def _darken(self) -> None:
        """Push everything drawn so far into the background."""
        veil = self.pygame.Surface((self.width, self.height), self.pygame.SRCALPHA)
        veil.fill((0, 0, 0, 175))
        self.surface.blit(veil, (0, 0))

    def _draw_red_x(self) -> None:
        # The cream outline goes under both bars so they read as one shape.
        for color, reach, half in ((CREAM, 212, 50), (LOSE_RED, 202, 38)):
            for lean in (1, -1):
                corners = ((-reach, -half), (reach, -half), (reach, half), (-reach, half))
                self.pygame.draw.polygon(self.surface, color, [
                    (self.width / 2 + (x - lean * y) * 0.7071, self.height / 2 + (lean * x + y) * 0.7071)
                    for x, y in corners
                ])

    def render_out_of_food(self, emphasize, grid=None, stock=None) -> None:
        emphasize = bool(emphasize)
        self.last_state = "out_of_food"
        self.last_emphasize = emphasize
        self.last_winning_lines = []
        self.last_win_rects = []
        if grid is not None:
            self.last_grid = as_grid(grid)
        if stock is not None:
            self.last_stock = _as_stock(stock)
        title = "EMPTY" if emphasize else "OUT OF FOOD"
        self._header(title, EMPTY_ACCENT)
        if self.last_grid is not None:
            self._draw_resting_reels(self.last_grid)
        art = self._images["out_of_food"]
        if emphasize:
            art = self.pygame.transform.scale(
                art, (int(art.get_width() * 1.06), int(art.get_height() * 1.06))
            )
        veil = self.pygame.Surface((self.width, self.height), self.pygame.SRCALPHA)
        veil.fill((40, 0, 0, 120 if emphasize else 80))
        self.surface.blit(veil, (0, 0))
        x = (self.width - art.get_width()) // 2
        y = (self.height - art.get_height()) // 2 + 8
        self.surface.blit(art, (x, y))
        msg = self._pixel_text("NO FOOD", 40, GOLD_LT, scale=3)
        self.surface.blit(msg, ((self.width - msg.get_width()) // 2, self.height - 58))
        self._footer_stock(self.last_stock, accent=EMPTY_ACCENT)
        if emphasize:
            self.pygame.draw.rect(self.surface, EMPTY_ACCENT, (8, 8, self.width - 16, self.height - 16), width=12)
