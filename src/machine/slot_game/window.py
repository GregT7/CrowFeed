"""The slot machine's screen. The Pi and mock displays only differ in how they open it."""

from __future__ import annotations

import io
import threading
from typing import Optional

import pygame
from PIL import Image

from slot_game.animator import SpinAnimator
from slot_game.renderer import DISPLAY_HEIGHT, DISPLAY_WIDTH, SlotRenderer


class SlotWindow:
    """Shows each state of the slot. Subclasses open the screen and copy frames to it."""

    def __init__(self, config: Optional[dict] = None):
        self.config = config or {}
        self.width = int(self.config.get("display_width", DISPLAY_WIDTH))
        self.height = int(self.config.get("display_height", DISPLAY_HEIGHT))
        self._screen = None
        self._closed = False
        self._draw_lock = threading.Lock()
        self._ui_thread = threading.current_thread()
        self._present_pending = False
        if not pygame.get_init():
            pygame.init()
        if not pygame.display.get_init():
            pygame.display.init()
        self._open_screen()
        self.renderer = SlotRenderer(self.width, self.height)
        self._spin = SpinAnimator(self)

    def _open_screen(self) -> None:
        raise NotImplementedError

    def _present(self) -> None:
        """Copy the finished frame to the screen."""
        raise NotImplementedError

    def _can_present(self) -> bool:
        """pygame.display.flip() only works on the thread that opened the window."""
        if threading.current_thread() is self._ui_thread:
            self._present_pending = False
            return True
        self._present_pending = True
        return False

    def flush_present(self) -> None:
        """Show a frame that a background thread, such as Flask, could not flip."""
        if self._closed or not self._present_pending:
            return
        with self._draw_lock:
            if self._closed or not self._present_pending:
                return
            self._present()

    @property
    def last_state(self):
        return self.renderer.last_state

    @property
    def last_grid(self):
        return self.renderer.last_grid

    @property
    def last_win_rects(self):
        return list(self.renderer.last_win_rects)

    @property
    def last_surface(self):
        return self.renderer.surface

    @property
    def cell_rects(self):
        return self.renderer.cell_rects

    def snapshot_hash(self) -> str:
        return self.renderer.snapshot_hash()

    def cell_center(self, row: int, col: int) -> tuple[int, int]:
        return self.renderer.cell_center(row, col)

    def snapshot_jpeg(self) -> bytes:
        """JPEG of the current slot frame, including offscreen and HDMI output."""
        if self._closed:
            return b""
        with self._draw_lock:
            surface = self.renderer.surface
            if surface is None:
                return b""
            try:
                buffer = io.BytesIO()
                pygame.image.save(surface, buffer, "frame.jpg")
                data = buffer.getvalue()
                if data.startswith(b"\xff\xd8"):
                    return data
            except Exception:
                pass
            raw = pygame.image.tostring(surface, "RGB")
            size = surface.get_size()
        image = Image.frombytes("RGB", size, raw)
        buffer = io.BytesIO()
        image.save(buffer, format="JPEG", quality=60, optimize=False)
        return buffer.getvalue()

    def _show(self, render, *args) -> None:
        self._spin.stop()
        with self._draw_lock:
            render(*args)
            self.renderer.draw_network()
            self._present()

    def set_network(self, wifi: str, ip: str) -> None:
        """Show this Wi-Fi name and IP address along the bottom of every screen."""
        network = (str(wifi or ""), str(ip or ""))
        with self._draw_lock:
            if self._closed or network == self.renderer.network:
                return
            self.renderer.network = network
            if self.renderer.last_state is not None:
                self.renderer.draw_network()
                self._present()

    def show_idle(self, grid, stock, stopped) -> None:
        self._show(self.renderer.render_idle, grid, stock, stopped)

    def show_tray(self, food) -> None:
        self._show(self.renderer.render_tray, food)

    def show_pay(self, food, progress=0.0) -> None:
        self._show(self.renderer.render_pay, food, progress)

    def show_spin(self, frame_state) -> None:
        self._spin.start(frame_state)

    def tick_spin(self) -> None:
        """Advance the reel animation. Call this from the main thread."""
        self._spin.tick()

    def show_win(self, grid, winning_lines) -> None:
        self._show(self.renderer.render_win, grid, winning_lines)

    def show_win_popup(self, grid, winning_lines) -> None:
        self._show(self.renderer.render_win_popup, grid, winning_lines)

    def show_lose(self, grid) -> None:
        self._show(self.renderer.render_lose, grid)

    def show_out_of_food(self, emphasize) -> None:
        self._show(self.renderer.render_out_of_food, emphasize)

    def set_rolls(self, left, total) -> None:
        self.renderer.rolls = (int(left), int(total))

    def show_rolls(self, counted) -> None:
        self._show(self.renderer.render_rolls, counted)

    def show_start(self, progress, grid, stock) -> None:
        self._show(self.renderer.render_start, progress, grid, stock)

    def show_end(self, progress) -> None:
        self._show(self.renderer.render_end, progress)

    def show_health_pin(self, pin: str) -> None:
        self._show(self.renderer.render_health_pin, pin)

    def close(self) -> None:
        if self._closed:
            return
        self._spin.stop()
        self._closed = True
        self._screen = None
        if pygame.display.get_init():
            pygame.display.quit()
