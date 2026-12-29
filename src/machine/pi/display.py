"""Raspberry Pi fullscreen pygame display for the 1024x600 HDMI panel."""

from __future__ import annotations

import os
import time
from pathlib import Path
from typing import Optional

import pygame

from slot_game.window import SlotWindow

DESKTOP_WAIT_S = 30.0


def desktop_session(runtime: Path, x11_dir: Path, home: Path) -> dict:
    """Environment variables that open a window inside a running desktop session."""
    found = {}
    wayland = sorted(path.name for path in runtime.glob("wayland-*") if not path.name.endswith(".lock"))
    if wayland:
        found["XDG_RUNTIME_DIR"] = str(runtime)
        found["WAYLAND_DISPLAY"] = wayland[0]
    screens = sorted(path.name[1:] for path in x11_dir.glob("X[0-9]*"))
    if screens:
        found["DISPLAY"] = f":{screens[0]}"
        auth = home / ".Xauthority"
        if auth.is_file():
            found["XAUTHORITY"] = str(auth)
    return found


def boots_to_desktop(systemd: Path = Path("/etc/systemd/system")) -> bool:
    target = systemd / "default.target"
    if not (systemd / "display-manager.service").exists():
        return False
    return not target.exists() or os.path.realpath(target).endswith("graphical.target")


def use_desktop_session(wait_s: float = DESKTOP_WAIT_S) -> None:
    """Point SDL at the desktop session, which a systemd service does not inherit."""
    if not hasattr(os, "getuid") or any(os.environ.get(name) for name in ("SDL_VIDEODRIVER", "DISPLAY", "WAYLAND_DISPLAY")):
        return
    if not boots_to_desktop():
        return
    runtime = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")
    deadline = time.monotonic() + wait_s
    while True:
        found = desktop_session(runtime, Path("/tmp/.X11-unix"), Path.home())
        if found:
            os.environ.update(found)
            return
        if time.monotonic() >= deadline:
            return
        time.sleep(0.5)


class PiDisplay(SlotWindow):
    """Fullscreen 1024x600 output on the owned Hosyond HDMI display."""

    def __init__(self, config: Optional[dict] = None):
        self.handles_events = True
        use_desktop_session()
        os.environ.setdefault("SDL_VIDEO_MINIMIZE_ON_FOCUS_LOSS", "0")
        super().__init__(config)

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
        if self.handles_events:
            pygame.event.pump()

    def minimize(self) -> bool:
        """Hide the game in the desktop taskbar while it keeps running."""
        with self._draw_lock:
            if self._closed or self._screen is None:
                return False
            return bool(pygame.display.iconify())

    def redraw(self) -> None:
        with self._draw_lock:
            self._present()
