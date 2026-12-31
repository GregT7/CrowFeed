"""Mock display: a resizable window on Windows, or offscreen for tests."""

from __future__ import annotations

import os
from typing import Optional

import pygame

from slot_game.window import SlotWindow


def _want_headless(headless: Optional[bool]) -> bool:
    if headless is not None:
        return bool(headless)
    if os.environ.get("CROWFEED_HEADLESS", "").strip().lower() in {"1", "true", "yes"}:
        return True
    return os.environ.get("SDL_VIDEODRIVER", "").strip().lower() == "dummy"


class MockDisplay(SlotWindow):
    """Windowed pygame display when a screen exists; offscreen otherwise.

    Tests can inspect last_state, last_grid, last_win_rects, cell_rects,
    last_surface, and snapshot_hash() without a visible window.
    """

    def __init__(self, config: Optional[dict] = None, headless: Optional[bool] = None):
        if headless is None:
            headless = (config or {}).get("headless")
        self.headless = _want_headless(headless)
        if self.headless:
            os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
        super().__init__(config)

    def _open_screen(self) -> None:
        try:
            if self.headless:
                self._screen = pygame.display.set_mode((self.width, self.height), pygame.HIDDEN)
            else:
                self._screen = pygame.display.set_mode(self._fit_window_size(), pygame.RESIZABLE)
                pygame.display.set_caption("CrowFeed")
        except pygame.error:
            # No usable window: keep rendering offscreen so tests still run.
            self.headless = True
            self._screen = None

    def _fit_window_size(self) -> tuple[int, int]:
        try:
            info = pygame.display.Info()
            max_w = max(640, int(info.current_w) - 80)
            max_h = max(400, int(info.current_h) - 120)
        except pygame.error:
            max_w, max_h = self.width, self.height
        scale = min(max_w / float(self.width), max_h / float(self.height), 1.0)
        return max(320, int(self.width * scale)), max(200, int(self.height * scale))

    def _present(self) -> None:
        if self._closed or self._screen is None:
            return
        if not self._can_present():
            return
        target = self._screen.get_size()
        frame = self.renderer.surface
        if frame.get_size() != target:
            frame = pygame.transform.scale(frame, target)
        self._screen.blit(frame, (0, 0))
        pygame.display.flip()

    def resize_window(self, size) -> None:
        # The spin thread may be drawing, so swap the window under its lock.
        with self._draw_lock:
            if self._closed or self._screen is None:
                return
            self._screen = pygame.display.set_mode(size, pygame.RESIZABLE)
            self._present()
