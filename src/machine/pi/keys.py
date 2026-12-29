"""Window events on the Pi: F11 or Ctrl+Alt+M minimizes the game to the desktop."""

from __future__ import annotations

import pygame

RESTORE_EVENTS = {
    getattr(pygame, name)
    for name in ("WINDOWRESTORED", "WINDOWSHOWN", "WINDOWEXPOSED", "WINDOWFOCUSGAINED", "VIDEOEXPOSE")
    if hasattr(pygame, name)
}


def wants_minimize(event) -> bool:
    if event.type != pygame.KEYDOWN:
        return False
    if event.key == pygame.K_F11:
        return True
    mods = getattr(event, "mod", 0)
    return event.key == pygame.K_m and bool(mods & pygame.KMOD_CTRL) and bool(mods & pygame.KMOD_ALT)


class PiKeys:
    HELP = "Waiting for the arcade button. Press F11 or Ctrl+Alt+M to minimize."

    def __init__(self, display):
        self.display = display
        display.handles_events = False

    def poll(self) -> bool:
        """Handle waiting window events. The Pi game never quits from the keyboard."""
        if not pygame.display.get_init():
            return False
        redraw = False
        for event in pygame.event.get():
            if wants_minimize(event):
                self.display.minimize()
                redraw = False
            elif event.type in RESTORE_EVENTS:
                redraw = True
        if redraw:
            self.display.redraw()
        return False
