"""Keyboard control for the mock window: SPACE spins, M mutes, ESC or Q quits."""

from __future__ import annotations

import pygame


class MockKeys:
    HELP = "Press SPACE to spin, M to mute. ESC or Q to quit."

    def __init__(self, button, display, audio):
        self.button = button
        self.display = display
        self.audio = audio

    def poll(self) -> bool:
        """Handle waiting window events. Returns True when the user wants to quit."""
        if not pygame.display.get_init():
            return False
        wants_quit = False
        for event in pygame.event.get():
            if event.type == pygame.QUIT:
                wants_quit = True
            elif event.type == pygame.VIDEORESIZE:
                self.display.resize_window(event.size)
            elif event.type == pygame.KEYDOWN:
                if event.key in (pygame.K_ESCAPE, pygame.K_q):
                    wants_quit = True
                elif event.key in (pygame.K_SPACE, pygame.K_RETURN):
                    self.button.queue_press()
                elif event.key == pygame.K_m:
                    self.audio.set_muted(not self.audio.muted)
                    print(f"Sound {'off' if self.audio.muted else 'on'}.", flush=True)
        return wants_quit
