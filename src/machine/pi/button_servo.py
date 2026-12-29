"""Raspberry Pi GPIO button and servo.

gpiozero is imported only when these classes are constructed, so Windows
imports of this module stay safe.
"""

from __future__ import annotations

import time


def _import_gpiozero():
    try:
        import gpiozero  # type: ignore
    except ImportError as exc:
        raise RuntimeError(
            "gpiozero is required for the Pi button and servo. "
            "Install gpiozero on Raspberry Pi OS. "
            "On Windows, run with --mock instead."
        ) from exc
    return gpiozero


class PiButton:
    """Arcade button on GPIO, pull-up, switch to GND."""

    def __init__(self, gpio: int = 17, debounce_ms: int = 50):
        gpiozero = _import_gpiozero()
        bounce = max(0.0, float(debounce_ms) / 1000.0)
        self._button = gpiozero.Button(gpio, pull_up=True, bounce_time=bounce)
        self._was_pressed = False

    def poll_press(self) -> bool:
        pressed = bool(self._button.is_pressed)
        edge = pressed and not self._was_pressed
        self._was_pressed = pressed
        return edge

    def close(self) -> None:
        self._button.close()


class PiServo:
    """One-servo MVP: dispense(food) pulses the owned LFD-01M on PWM GPIO."""

    def __init__(self, gpio: int = 12):
        gpiozero = _import_gpiozero()
        self._servo = gpiozero.Servo(gpio)
        self.gpio = gpio

    def dispense(self, food: str) -> bool:
        # food is accepted so a later multi-servo indexer can branch on it.
        del food
        try:
            self._servo.max()
            time.sleep(0.45)
            self._servo.min()
            time.sleep(0.45)
            self._servo.mid()
            return True
        except Exception:
            return False

    def close(self) -> None:
        try:
            self._servo.mid()
        finally:
            self._servo.close()
