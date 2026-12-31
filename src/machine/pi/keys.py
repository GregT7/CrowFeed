"""Window events on the Pi: SPACE spins, M mutes, ESC or Q quits."""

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
    HELP = "Press SPACE to spin, M to mute. ESC or Q to quit. F11 minimizes."

    def __init__(self, display, button, audio):
        self.display = display
        self.button = button
        self.audio = audio
        display.handles_events = False

    def poll(self) -> bool:
        """Handle waiting window events. Returns True when the user wants to quit."""
        if not pygame.display.get_init():
            return False
        wants_quit = False
        redraw = False
        for event in pygame.event.get():
            if event.type == pygame.QUIT:
                wants_quit = True
            elif event.type == pygame.VIDEORESIZE:
                resize = getattr(self.display, "resize_window", None)
                if callable(resize):
                    resize(event.size)
            elif wants_minimize(event):
                self.display.minimize()
                redraw = False
            elif event.type in RESTORE_EVENTS:
                redraw = True
            elif event.type == pygame.KEYDOWN:
                if event.key in (pygame.K_ESCAPE, pygame.K_q):
                    wants_quit = True
                elif event.key in (pygame.K_SPACE, pygame.K_RETURN):
                    self.button.queue_press()
                elif event.key == pygame.K_m:
                    self.audio.set_muted(not self.audio.muted)
                    print(f"Sound {'off' if self.audio.muted else 'on'}.", flush=True)
        if redraw:
            self.display.redraw()
        return wants_quit
