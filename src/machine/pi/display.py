"""Raspberry Pi fullscreen pygame display for the 1024x600 HDMI panel."""

from __future__ import annotations

import pygame

from slot_game.window import SlotWindow


class PiDisplay(SlotWindow):
    """Fullscreen 1024x600 output on the owned Hosyond HDMI display."""

    def _open_screen(self) -> None:
        try:
            self._screen = pygame.display.set_mode((self.width, self.height), pygame.FULLSCREEN)
        except pygame.error as exc:
            raise RuntimeError(
                f"Pi display could not open fullscreen {self.width}x{self.height} over HDMI: {exc}"
            ) from exc
        pygame.display.set_caption("CrowFeed")
        pygame.mouse.set_visible(False)

    def _present(self) -> None:
        if self._closed or self._screen is None:
            return
        self._screen.blit(self.renderer.surface, (0, 0))
        pygame.display.flip()
        pygame.event.pump()
