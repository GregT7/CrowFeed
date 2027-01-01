"""Draws every screen of the slot machine at 1024x600."""

from __future__ import annotations

import hashlib
import math
import time
from typing import Any, Optional, Sequence

import numpy as np
import pygame
from PIL import Image

from assets import ensure_assets, food_path, out_of_food_path, small_food_path
from slot_game import cabinet, timeline
from slot_game.slot import BLANK, FOODS, REEL_SYMBOLS
from slot_game.timeline import MAX_ROLL_COINS

DISPLAY_WIDTH = 1024
DISPLAY_HEIGHT = 600

LOSE_RED = (226, 24, 24)
CREAM = cabinet.CREAM
REEL_BG = (18, 14, 14)

COIN_GOLD = cabinet.COIN_GOLD
COIN_SHINE = cabinet.COIN_SHINE
COIN_GEM = cabinet.COIN_GEM

# One (rectangle, lit cell) color pair per winning line, first line first.
# Fills are vivid; a dark shadow under each food keeps the white outline readable.
LINE_COLORS = (
    ((255, 230, 40), (214, 150, 0)),  # gold
    ((40, 190, 255), (0, 120, 220)),  # blue
    ((255, 80, 180), (220, 30, 120)),  # pink
    ((50, 255, 110), (0, 170, 60)),  # green
    ((255, 160, 30), (230, 100, 0)),  # orange
    ((200, 120, 255), (140, 50, 220)),  # purple
)

STRIP_H = 28
STRIP_BG = cabinet.WOOD[2]
STRIP_EDGE = cabinet.WOOD[5]
STRIP_TEXT = cabinet.CREAM

# Reels are drawn as the front of a drum. The radius is in cell heights, picked
# so rows sit on their normal centers at rest and neighbors stay out of sight.
DRUM_RADIUS = 1.9
DRUM_ROW_ANGLE = math.asin(1.0 / DRUM_RADIUS)

def _scale_rgba(pixels: np.ndarray, scale: float) -> np.ndarray:
    """Nearest-neighbor scale of an RGBA sprite."""
    if scale == 1:
        return pixels
    h, w = pixels.shape[:2]
    image = Image.fromarray(pixels, "RGBA")
    scaled = image.resize((max(1, round(w * scale)), max(1, round(h * scale))), Image.NEAREST)
    return np.array(scaled)


def _surface(pixels: np.ndarray):
    """A pygame surface from an (h, w, 3 or 4) array."""
    h, w, depth = pixels.shape
    data = np.ascontiguousarray(pixels).tobytes()
    if depth == 4:
        return pygame.image.fromstring(data, (w, h), "RGBA").convert_alpha()
    return pygame.image.fromstring(data, (w, h), "RGB").convert()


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
            copied.append(name if name in REEL_SYMBOLS else FOODS[0])
        out.append(copied)
    return out


def _as_stock(stock) -> dict[str, int]:
    """Counts per food, or nothing when the stock is unknown."""
    if stock is None:
        return {}
    if hasattr(stock, "remaining") and callable(stock.remaining):
        stock = stock.remaining()
    if isinstance(stock, dict):
        return {food: int(stock.get(food, 0)) for food in FOODS}
    if isinstance(stock, (list, tuple)) and len(stock) == 4:
        return {food: int(stock[i]) for i, food in enumerate(FOODS)}
    return {}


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
        self.last_food = None
        self.last_pay_progress = 0.0
        self.last_grid = None
        self.last_winning_lines: list[dict] = []
        self.last_win_rects: list[tuple[int, int, int, int]] = []
        self.last_popup_rects: list[tuple[int, int, int, int]] = []
        self.last_stock: dict[str, int] = {}
        self.network = None  # (wifi, ip), or None to leave the strip off
        self._strip = None
        self._strip_key = None
        self.last_stopped = False
        self.last_emphasize = False
        self.rolls = None  # (left, total), or None to leave the counter off
        self._still = None
        self.last_spin_offsets = [0.0, 0.0, 0.0]
        self._spin_background = None
        self._spin_background_key = None
        self._layout()
        self._load_images()
        self._backboard = self._scaled(cabinet.boards(self.art_w, self.art_h, 1))
        self._shutter = self._scaled(cabinet.boards(self.art_w, self.art_h, 2))

    def _layout(self) -> None:
        # The cabinet is drawn small and scaled up, by a whole number when one fits.
        scale = min(self.height / 200, self.width / cabinet.MIN_WIDTH)
        whole = round(scale)
        if whole >= 1 and self.height / whole >= cabinet.MIN_HEIGHT and self.width / whole >= cabinet.MIN_WIDTH:
            scale = whole
        # The cabinet stops above the network strip.
        self.cabinet_h = self.height - STRIP_H
        self.art_w, self.art_h = round(self.width / scale), round(self.cabinet_h / scale)
        self.sx, self.sy = self.width / self.art_w, self.cabinet_h / self.art_h
        art = self.art = cabinet.Layout(self.art_w, self.art_h)
        self.header_h = self._y(cabinet.HEADER)
        self.footer_h = self.height - self._y(art.footer_top)
        self.cell_w = self._x(art.left + art.cell_w) - self._x(art.left)
        self.cell_h = round(art.cell_h * self.sy)
        self.cell_size = min(self.cell_w, self.cell_h)
        self.gap = round(cabinet.GAP * self.sx)
        self.grid_left, self.grid_top = self._x(art.left), self._y(art.top)
        self.cell_rects: list[list[tuple[int, int, int, int]]] = [
            [(self._x(art.reel_x(col)), self.grid_top + row * self.cell_h, self.cell_w, self.cell_h) for col in range(3)]
            for row in range(3)
        ]

    def _x(self, x: float) -> int:
        return round(x * self.sx)

    def _y(self, y: float) -> int:
        return round(y * self.sy)

    def _scaled(self, pixels: np.ndarray):
        return self.pygame.transform.scale(_surface(pixels), (self.width, self.cabinet_h))

    def _up(self, pixels: np.ndarray):
        h, w = pixels.shape[:2]
        return self.pygame.transform.scale(_surface(pixels), (max(1, self._x(w)), max(1, self._y(h))))

    def _load_images(self) -> None:
        pygame = self.pygame
        art = self.art
        size = round(self.cell_size * 0.87)
        self._art = {}
        self._drum_size = size
        self._drum_images = {}
        for food in REEL_SYMBOLS:
            art_image = pygame.image.load(str(food_path(food))).convert_alpha()
            self._art[food] = art_image
            # Prescale every squash height so spinning never scales mid-frame.
            self._drum_images[food] = [
                pygame.transform.scale(art_image, (size, height)) for height in range(1, size + 1)
            ]
        self._icons = {
            food: _scale_rgba(
                cabinet.shadow_sprite(np.array(Image.open(small_food_path(food)).convert("RGBA"))),
                1.35,
            )
            for food in FOODS
        }
        empty = pygame.image.load(str(out_of_food_path())).convert_alpha()
        self._empty = pygame.transform.scale(empty, (720, 336))
        size = (self.cell_w, 3 * self.cell_h)
        self._drums = [pygame.transform.scale(_surface(cabinet.drum(art.cell_w, art.reel_h, col)), size) for col in range(3)]
        self._drum_shade = self._make_drum_shade()
        self._posts = [self._up(cabinet.post(art.reel_h, col + 2)) for col in range(2)]
        self._shutter_size = min(200, self.width // 5)
        self._shutter_art = {
            (food, side): pygame.transform.scale(self._art[food], (side, side))
            for food in FOODS
            for side in range(2, self._shutter_size + 30, 2)
        }
        self._texts = {}
        self._scenes = {}

    def snapshot_hash(self) -> str:
        raw = self.pygame.image.tostring(self.surface, "RGB")
        return hashlib.sha256(raw).hexdigest()

    def cell_center(self, row: int, col: int) -> tuple[int, int]:
        x, y, w, h = self.cell_rects[row][col]
        return x + w // 2, y + h // 2

    def _fill(self, color) -> None:
        self.surface.fill(color)

    def _pixel_text(self, text: str, size: int, color, scale: int = 2):
        key = (text, size, tuple(color), scale)
        cached = self._texts.get(key)
        if cached is None:
            if len(self._texts) > 256:
                self._texts.clear()
            cached = self._texts[key] = self._render_text(text, size, color, scale)
        return cached

    def _render_text(self, text: str, size: int, color, scale: int):
        pygame = self.pygame
        font = pygame.font.Font(None, max(12, size // scale))
        font.set_bold(True)
        # Lay glyphs out one by one with a little extra space between them.
        glyphs = [(font.render(ch, False, color), font.metrics(ch)[0][4] if font.metrics(ch)[0] else 0) for ch in text]
        width = sum(advance + 1 for _, advance in glyphs) + font.get_height()
        raw = pygame.Surface((max(1, width), font.get_height()), pygame.SRCALPHA)
        x = 0
        for glyph, advance in glyphs:
            raw.blit(glyph, (x, 0))
            x += advance + 1
        raw = raw.subsurface((0, 0, max(1, x), raw.get_height())).copy()
        if scale <= 1:
            return raw
        return pygame.transform.scale(raw, (raw.get_width() * scale, raw.get_height() * scale))

    def _scene(self, title: str, colors, lights: str, stock: dict[str, int]):
        """The cabinet with its header and footer, cached because it rarely changes."""
        key = (title, lights, self.rolls, tuple(stock.get(food) for food in FOODS))
        scene = self._scenes.get(key)
        if scene is None:
            if len(self._scenes) > 8:
                self._scenes.clear()
            pixels = cabinet.cabinet(self.art_w, self.art_h, lights, self.rolls is None).copy()
            self._header(pixels, title, colors)
            self._footer_stock(pixels, stock)
            scene = self._scenes[key] = self._scaled(pixels)
        self.surface.blit(scene, (0, 0))

    def _header(self, pixels, title: str, colors) -> None:
        art = self.art
        left_end, right_start = 12, art.w - 12
        if self.rolls is not None:
            left, total = self.rolls
            word = cabinet.label("ROLLS", cabinet.TAN)
            count = cabinet.label(str(left), cabinet.GOLD[4])
            # Scale the rolls label up so it reads from across the room.
            word = _scale_rgba(word, 1.35)
            count = _scale_rgba(count, 1.35)
            cabinet.paste(pixels, word, 10, 5)
            cabinet.paste(pixels, count, 10 + word.shape[1] + 6, 5)
            left_end = 10 + word.shape[1] + 6 + count.shape[1]
            if 0 < total <= MAX_ROLL_COINS:
                rows = 1 if total <= 10 else 2
                per_row = -(-total // rows)
                coin_art = cabinet.coin(True)
                step = coin_art.shape[1] + 2
                right_start = art.w - 10 - (per_row * step - 2)
                for i in range(total):
                    row, col = divmod(i, per_row)
                    y = 4 if rows == 1 else 1 + row * (coin_art.shape[0] - 1)
                    cabinet.paste(pixels, cabinet.coin(i < left), right_start + col * step, y)
        head = cabinet.title(title, colors)
        width = head.shape[1]
        x = (art.w - width) // 2
        if x < left_end + 6 or x + width > right_start - 6:
            x = left_end + (right_start - left_end - width) // 2
            if width > right_start - left_end - 8:
                head = cabinet.title(title, colors, big=False)
                x = left_end + (right_start - left_end - head.shape[1]) // 2
                cabinet.paste(pixels, head, x, 6)
                return
        cabinet.paste(pixels, head, x, 4)

    def _footer_stock(self, pixels, stock: dict[str, int]) -> None:
        art = self.art
        middle = art.footer_top + cabinet.FOOTER // 2 - 1
        for i, food in enumerate(FOODS):
            if food not in stock:
                continue
            icon = self._icons[food]
            count = stock[food]
            text = cabinet.label(str(count), CREAM if count else cabinet.RED)
            width = icon.shape[1] + 3 + text.shape[1]
            x = art.w * (2 * i + 1) // 8 - width // 2
            cabinet.paste(pixels, icon, x, middle - (icon.shape[0] - 2) // 2)
            cabinet.paste(pixels, text, x + icon.shape[1] + 3, middle - 5)

    def network_text(self) -> str:
        wifi, ip = self.network or ("", "")
        if not wifi and not ip:
            return "No network"
        return f"Wi-Fi: {wifi or 'None'}    IP: {ip or 'None'}"

    def draw_network(self) -> None:
        """Lay the Wi-Fi and IP strip over the bottom of the finished frame."""
        if self.network is None:
            return
        if self._strip_key != self.network:
            pixels = cabinet.wood_strip(self.art_w, max(8, round(STRIP_H / max(self.sy, 1))))
            pixels[:, :] = STRIP_BG
            pixels[0, :] = STRIP_EDGE
            text = cabinet.label(self.network_text().replace("\0", ""), STRIP_TEXT)
            x = max(2, (pixels.shape[1] - text.shape[1]) // 2)
            y = max(0, (pixels.shape[0] - text.shape[0]) // 2)
            cabinet.paste(pixels, text, x, y)
            strip = self.pygame.transform.scale(_surface(pixels), (self.width, STRIP_H))
            self._strip, self._strip_key = strip, self.network
        self.surface.blit(self._strip, (0, self.height - STRIP_H))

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
        band = 8
        for y in range(0, height, band):
            reach = abs((y + band / 2) / self.cell_h - 1.5) / DRUM_RADIUS
            depth = (1.0 - math.sqrt(1.0 - min(reach, 0.99) ** 2)) / edge
            shade.fill((20, 10, 6, min(255, int(175 * depth**1.4))), (0, y, self.cell_w, band))
        return shade

    def _draw_drum(self, col: int, symbols: Sequence[str], top: float = 0.0) -> None:
        """Draw one reel. symbols[i] sits at row i + top, and rows may be fractional."""
        window = self._reel_window(col)
        center_y = window.y + window.h / 2.0
        radius = DRUM_RADIUS * self.cell_h
        previous = self.surface.get_clip()
        self.surface.set_clip(window)
        self.surface.blit(self._drums[col], window.topleft)
        line = max(1, round(self.sy))
        inset = round(2 * self.sx)
        first = math.floor(-top) - 2
        for index in range(first, first + 8):
            seam = (index + top - 1.5) * DRUM_ROW_ANGLE
            if abs(seam) < math.pi / 2:
                y = round(center_y + radius * math.sin(seam))
                self.surface.fill(cabinet.REEL[2], (window.x + inset, y - line, window.w - 2 * inset, line))
                self.surface.fill(cabinet.SEAM, (window.x + inset, y, window.w - 2 * inset, line))
            self._draw_drum_food(col, symbols[index % len(symbols)], index + top)
        self.surface.blit(self._drum_shade, window.topleft)
        self.surface.set_clip(previous)

    def _draw_drum_food(self, col: int, food: str, row: float, shadow: bool = False) -> None:
        window = self._reel_window(col)
        angle = (row - 1.0) * DRUM_ROW_ANGLE
        if abs(angle) >= math.pi / 2:
            return
        height = max(1, round(self._drum_size * math.cos(angle)))
        x = window.x + (window.w - self._drum_size) // 2
        y = round(window.y + window.h / 2.0 + DRUM_RADIUS * self.cell_h * math.sin(angle) - height / 2.0)
        image = self._drum_images[food][height - 1]
        if shadow:
            shade = image.copy()
            shade.fill((0, 0, 0, 160), special_flags=self.pygame.BLEND_RGBA_MULT)
            self.surface.blit(shade, (x + 3, y + 3))
        self.surface.blit(image, (x, y))

    def _draw_posts(self) -> None:
        for col, image in enumerate(self._posts):
            x, y, w, _h = self.cell_rects[0][col]
            self.surface.blit(image, (x + w - round(2 * self.sx), y))

    def _draw_resting_reels(self, grid: Sequence[Sequence[str]]) -> None:
        for col in range(3):
            self._draw_drum(col, [grid[row][col] for row in range(3)])
        self._draw_posts()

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
                    self._draw_drum_food(col, grid[row][col], row, shadow=True)
                else:
                    self.surface.blit(veil, rect[:2])

    def _draw_spin_scene(self, parsed: dict, reels) -> None:
        # Only the reels move, so the cabinet and footer are drawn once and reused.
        key = (tuple(self.last_stock.items()), self.rolls)
        if self._spin_background_key != key:
            self._scene("SPIN", cabinet.TITLE_GOLD, "spin", self.last_stock)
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
        self._draw_posts()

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
            pygame.draw.rect(self.surface, LINE_COLORS[i % len(LINE_COLORS)][1], square)
            pygame.draw.rect(self.surface, LINE_COLORS[i % len(LINE_COLORS)][0], square, width=14)
            image = pygame.transform.scale(self._art[line["food"]], (icon, icon))
            shade = image.copy()
            shade.fill((0, 0, 0, 160), special_flags=pygame.BLEND_RGBA_MULT)
            dest = image.get_rect(center=square.center)
            self.surface.blit(shade, dest.move(4, 4))
            self.surface.blit(image, dest)

    def render_food(self, food, state: str, progress: float = 0.0) -> None:
        """Dark tray screen with one large still food. Pay scales and drops it."""
        name = str(food or FOODS[0])
        if name not in self._art:
            name = FOODS[0]
        progress = max(0.0, min(1.0, float(progress)))
        self.last_state = state
        self.last_food = name
        self.last_pay_progress = progress
        self.last_grid = None
        self.last_winning_lines = []
        self.last_win_rects = []
        self._fill((10, 8, 8))
        scale = 1.0
        drop = 0.0
        if state == "pay" and progress > 0:
            if progress < 0.45:
                scale = 1.0 + 0.4 * (progress / 0.45)
            else:
                scale = 1.4
                drop = (progress - 0.45) / 0.55
        side = int(min(self.width, self.height) * 0.62 * scale)
        image = self.pygame.transform.scale(self._art[name], (side, side))
        y = self.height // 2 + int(drop * self.height * 0.55)
        self.surface.blit(image, image.get_rect(center=(self.width // 2, y)))

    def render_tray(self, food) -> None:
        self.render_food(food, "tray", 0.0)

    def render_pay(self, food, progress: float = 0.0) -> None:
        state = "pay" if float(progress or 0) > 0 else "pay_idle"
        self.render_food(food, state, progress)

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
        self._scene("CROWFEED", cabinet.TITLE_GOLD, "idle", stock_map)
        self._draw_resting_reels(grid)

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
        self._scene("WIN", cabinet.TITLE_GOLD, "win", self.last_stock)
        self._draw_resting_reels(grid)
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
        self._scene("NO MATCH", cabinet.TITLE_TAN, "idle", self.last_stock)
        self._draw_resting_reels(grid)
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
            self._big_number(counted, self.height // 2, self.height * 0.5)
            return
        per_row = 5 if total <= 10 else 10
        rows = max(1, -(-total // per_row))
        step = min(170, (self.width - 120) // per_row)
        side = int(step * 0.92)
        coins = {lit: self.pygame.transform.scale(_surface(cabinet.coin(lit, big=True)), (side, side)) for lit in (True, False)}
        middle = self.height * 0.42
        for i in range(total):
            row, col = divmod(i, per_row)
            in_row = min(per_row, total - row * per_row)
            x = self.width / 2 + (col - (in_row - 1) / 2) * step
            y = middle + (row - (rows - 1) / 2) * step
            image = coins[i < counted]
            self.surface.blit(image, image.get_rect(center=(round(x), round(y))))
        self._big_number(counted, round(self.height * 0.82), self.height * 0.2)

    def _big_number(self, number: int, y: int, height: float) -> None:
        key = ("number", number, int(height))
        image = self._texts.get(key)
        if image is None:
            if len(self._texts) > 256:
                self._texts.clear()
            pixels = cabinet.title(str(number), big=False)
            h, w = pixels.shape[:2]
            k = max(1, int(min(height / h, (self.width - 80) / w)))
            image = self._texts[key] = self.pygame.transform.scale(_surface(pixels), (w * k, h * k))
        self.surface.blit(image, image.get_rect(center=(self.width // 2, y)))

    def _draw_shutters(self, opened: float, food_scales: Sequence[float]) -> None:
        """Draw the shutters over the scene, with two foods riding on each half."""
        half = self.width // 2
        slide = round(half * opened)
        self.surface.blit(self._still, (0, 0))
        self.surface.blit(self._shutter, (-slide, 0), (0, 0, half, self.height))
        self.surface.blit(self._shutter, (half + slide, 0), (half, 0, half, self.height))
        for i, food in enumerate(FOODS):
            size = round(self._shutter_size * food_scales[i] / 2) * 2
            if size <= 0:
                continue
            image = self._shutter_art.get((food, size))
            if image is None:
                image = self._shutter_art[(food, size)] = self.pygame.transform.scale(self._art[food], (size, size))
            x = self.width * (2 * i + 1) // 8 + (slide if i >= 2 else -slide)
            self.surface.blit(image, image.get_rect(center=(x, self.height // 2)))

    @staticmethod
    def _ease(value: float) -> float:
        value = max(0.0, min(1.0, value))
        return value * value * value * (value * (value * 6.0 - 15.0) + 10.0)

    @staticmethod
    def _pop(value: float) -> float:
        """Grow from 0 to 1, going slightly past full size on the way."""
        back = max(0.0, min(1.0, value)) - 1.0
        return 1.0 + 2.2 * back**3 + 1.2 * back**2

    def render_start(self, progress: float, grid, stock) -> None:
        """Foods pop up one by one on closed shutters, which then open on the reels."""
        if self.last_state != "start":
            self.render_idle(grid, stock, False)
            self._still = self.surface.copy()
            self.last_state = "start"
        t = progress * timeline.START_S
        scales = [self._pop((t - timeline.FOOD_GAP_S * i) / timeline.FOOD_POP_S) for i in range(4)]
        self._draw_shutters(self._ease((t - timeline.START_OPEN_S) / timeline.SHUTTER_S), scales)

    def render_end(self, progress: float) -> None:
        """Shutters close, the foods leave one by one, and the lights go down."""
        if self.last_state != "end":
            self._still = self.surface.copy()
            self.last_state = "end"
            self.last_winning_lines = []
            self.last_win_rects = []
        t = progress * timeline.END_S
        leaving = t - timeline.END_FOODS_S
        scales = [self._pop(1.0 - (leaving - timeline.FOOD_GAP_S * i) / timeline.FOOD_POP_S) for i in range(4)]
        self._draw_shutters(1.0 - self._ease((t - timeline.END_CLOSE_S) / timeline.SHUTTER_S), scales)
        dim = self._ease((t - timeline.END_DIM_S) / timeline.END_DIM_FOR_S)
        if dim > 0.0:
            if getattr(self, "_end_veil", None) is None:
                self._end_veil = self.pygame.Surface((self.width, self.height))
                self._end_veil.fill((0, 0, 0))
            self._end_veil.set_alpha(int(170 * dim))
            self.surface.blit(self._end_veil, (0, 0))
            label = self._game_over()
            label.set_alpha(int(255 * dim))
            self.surface.blit(label, label.get_rect(center=(self.width // 2, self.height // 2)))

    def _game_over(self):
        if getattr(self, "_game_over_art", None) is None:
            pygame = self.pygame
            front = self._pixel_text("GAME OVER", 150, CREAM, scale=6)
            back = self._pixel_text("GAME OVER", 150, (0, 0, 0), scale=6)
            edge = 6
            art = pygame.Surface((front.get_width() + 2 * edge, front.get_height() + 3 * edge), pygame.SRCALPHA)
            for dx in (-edge, 0, edge):
                for dy in (-edge, 0, edge, 2 * edge):
                    art.blit(back, (edge + dx, edge + dy))
            art.blit(front, (edge, edge))
            limit = self.width - 80
            if art.get_width() > limit:
                art = pygame.transform.scale(art, (limit, art.get_height() * limit // art.get_width()))
            self._game_over_art = art
        return self._game_over_art

    def _darken(self) -> None:
        """Push everything drawn so far into the background."""
        veil = self.pygame.Surface((self.width, self.height), self.pygame.SRCALPHA)
        veil.fill((0, 0, 0, 175))
        self.surface.blit(veil, (0, 0))

    def _draw_red_x(self) -> None:
        if getattr(self, "_red_x", None) is None:
            pygame = self.pygame
            block = 8
            side = 48
            art = pygame.Surface((side, side), pygame.SRCALPHA)
            for cy in range(side):
                for cx in range(side):
                    dx, dy = cx - side / 2 + 0.5, cy - side / 2 + 0.5
                    # Distance along and across the nearer diagonal bar.
                    along = min((abs(dx + dy), abs(dx - dy)), (abs(dx - dy), abs(dx + dy)), key=lambda p: p[1])
                    length, across = along[0] * 0.7071 * block, along[1] * 0.7071 * block
                    if length <= 202 and across <= 38:
                        art.set_at((cx, cy), LOSE_RED)
                    elif length <= 214 and across <= 50:
                        art.set_at((cx, cy), CREAM)
            self._red_x = pygame.transform.scale(art, (side * block, side * block))
        self.surface.blit(self._red_x, self._red_x.get_rect(center=(self.width // 2, self.height // 2)))

    def render_health_pin(self, pin: str) -> None:
        """Show a large PIN so the operator can match it on the phone."""
        self.last_state = "health_pin"
        self.last_winning_lines = []
        self.last_win_rects = []
        self._fill(cabinet.WOOD[2])
        title = self._up(cabinet.title("HEALTH PIN", big=False))
        digits = self._up(cabinet.title(str(pin), big=True))
        self.surface.blit(title, title.get_rect(center=(self.width // 2, self.height // 2 - 80)))
        self.surface.blit(digits, digits.get_rect(center=(self.width // 2, self.height // 2 + 20)))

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
        self._scene(title, cabinet.TITLE_RED, "idle", self.last_stock)
        if self.last_grid is not None:
            self._draw_resting_reels(self.last_grid)
        art = self._empty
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
        msg = self._up(cabinet.title("NO FOOD", big=False))
        self.surface.blit(msg, msg.get_rect(midtop=(self.width // 2, y + art.get_height() - msg.get_height() // 4)))
        if emphasize:
            self.pygame.draw.rect(self.surface, cabinet.RED, (8, 8, self.width - 16, self.height - 16), width=12)
