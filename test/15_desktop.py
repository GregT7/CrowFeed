"""The Pi game opens in the desktop session, minimizes on a shortcut, and redraws when restored."""

from __future__ import annotations

import os
import sys
import tempfile
from pathlib import Path
from unittest import mock

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

import pygame  # noqa: E402

from pi.display import PiDisplay, boots_to_desktop, desktop_session, use_desktop_session  # noqa: E402
from pi.keys import PiKeys  # noqa: E402

STOCK = {"peanuts": 5, "blueberries": 5, "grapes": 5, "mealworms": 5}
GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["mealworms", "peanuts", "blueberries"],
    ["grapes", "mealworms", "peanuts"],
]


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp)
        runtime, x11, home, systemd = (base / name for name in ("run", "x11", "home", "systemd"))
        for folder in (runtime, x11, home, systemd):
            folder.mkdir()

        check("no desktop session found", desktop_session(runtime, x11, home) == {})
        check("Lite does not boot to a desktop", not boots_to_desktop(systemd))
        (systemd / "display-manager.service").write_text("")
        check("a display manager boots to a desktop", boots_to_desktop(systemd))

        (runtime / "wayland-0").write_text("")
        (runtime / "wayland-0.lock").write_text("")
        (x11 / "X0").write_text("")
        (home / ".Xauthority").write_text("")
        found = desktop_session(runtime, x11, home)
        expected = {
            "XDG_RUNTIME_DIR": str(runtime),
            "WAYLAND_DISPLAY": "wayland-0",
            "DISPLAY": ":0",
            "XAUTHORITY": str(home / ".Xauthority"),
        }
        check("desktop session variables", found == expected, str(found))

    before = dict(os.environ)
    use_desktop_session(wait_s=0)
    check("an explicit video driver is kept", dict(os.environ) == before)

    display = PiDisplay({"display_width": 640, "display_height": 400})
    try:
        check("a standalone display handles its own events", display.handles_events)
        class FakeButton:
            def __init__(self) -> None:
                self.presses = 0

            def queue_press(self) -> None:
                self.presses += 1

        class FakeAudio:
            def __init__(self) -> None:
                self.muted = False

            def set_muted(self, muted: bool) -> None:
                self.muted = bool(muted)

        button = FakeButton()
        audio = FakeAudio()
        keys = PiKeys(display, button, audio)
        check("the key handler takes over events", not display.handles_events)
        display.show_idle(GRID, STOCK, False)
        pygame.event.clear()

        def send(*events) -> tuple[int, int]:
            for event in events:
                pygame.event.post(event)
            with mock.patch.object(pygame.display, "iconify", return_value=True) as iconify, mock.patch.object(
                display, "redraw", wraps=display.redraw
            ) as redraw:
                keys.poll()
                return iconify.call_count, redraw.call_count

        key = lambda code, mod=0: pygame.event.Event(pygame.KEYDOWN, key=code, mod=mod)  # noqa: E731
        check("F11 minimizes", send(key(pygame.K_F11)) == (1, 0))
        check("Ctrl+Alt+M minimizes", send(key(pygame.K_m, pygame.KMOD_LCTRL | pygame.KMOD_LALT)) == (1, 0))
        send(key(pygame.K_m))
        check("M mutes", audio.muted)
        send(key(pygame.K_SPACE))
        check("SPACE queues a spin", button.presses == 1, str(button.presses))
        pygame.event.post(key(pygame.K_ESCAPE))
        check("ESC quits", keys.poll() is True)
        pygame.event.post(pygame.event.Event(pygame.QUIT))
        check("closing the window quits", keys.poll() is True)

        restored = pygame.event.Event(getattr(pygame, "WINDOWRESTORED", pygame.VIDEOEXPOSE))
        with mock.patch.object(pygame.display, "flip", wraps=pygame.display.flip) as flip:
            check("restoring redraws once", send(restored, restored) == (0, 1))
            check("the redraw reaches the screen", flip.call_count == 1, str(flip.call_count))
    finally:
        display.close()

    check("a closed display cannot minimize", display.minimize() is False)
    check("polling after close is safe", keys.poll() is False)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
