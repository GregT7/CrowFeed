"""Raspberry Pi GPIO button and servo.

gpiozero is imported only when these classes are constructed, so Windows
imports of this module stay safe.
"""

from __future__ import annotations

import time

# One LFD-01M-class servo per food. Keep button 17 and I2S 18/19/21 free.
DEFAULT_SERVO_GPIO = {
    "peanuts": 12,
    "blueberries": 13,
    "grapes": 16,
    "mealworms": 20,
}

# Pocket cycle: rest/fill under the hopper, dump to the crow tray, return.
FILL_VALUE = -1
DUMP_VALUE = 1
MOVE_S = 0.45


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


def servo_gpio_map(config: dict | None = None) -> dict[str, int]:
    """Return food -> PWM GPIO. Missing foods keep the CRFD-7 defaults."""
    mapped = dict(DEFAULT_SERVO_GPIO)
    raw = None if config is None else config.get("servo_gpio")
    if isinstance(raw, dict):
        for food, default in DEFAULT_SERVO_GPIO.items():
            if food in raw:
                mapped[food] = int(raw[food])
            else:
                mapped[food] = default
    return mapped


class PiButton:
    """Arcade button on GPIO, pull-up, switch to GND."""

    def __init__(self, gpio: int = 17, debounce_ms: int = 50):
        gpiozero = _import_gpiozero()
        bounce = max(0.0, float(debounce_ms) / 1000.0)
        self._button = gpiozero.Button(gpio, pull_up=True, bounce_time=bounce)
        self._was_pressed = False
        self._queued = 0

    def queue_press(self) -> None:
        """Treat a keyboard spin as one arcade-button press."""
        self._queued += 1

    def poll_press(self) -> bool:
        pressed = bool(self._button.is_pressed)
        edge = pressed and not self._was_pressed
        self._was_pressed = pressed
        if self._queued:
            self._queued -= 1
            return True
        return edge

    def close(self) -> None:
        self._button.close()


class PiServo:
    """One hopper-gate LFD-01M: fill pocket, dump to the tray, return to fill."""

    def __init__(self, gpio: int = 12):
        gpiozero = _import_gpiozero()
        self._servo = gpiozero.Servo(gpio)
        self.gpio = gpio
        self._servo.value = FILL_VALUE

    def dispense(self, food: str) -> bool:
        # food is accepted so the bank and mocks share one dispense(food) call.
        del food
        try:
            self._servo.value = FILL_VALUE
            time.sleep(MOVE_S)
            self._servo.value = DUMP_VALUE
            time.sleep(MOVE_S)
            self._servo.value = FILL_VALUE
            time.sleep(MOVE_S)
            return True
        except Exception:
            return False

    def nudge(self) -> bool:
        """Move a little, then return to the fill pose, without dumping food."""
        try:
            current = float(self._servo.value if self._servo.value is not None else FILL_VALUE)
            self._servo.value = max(-1.0, min(1.0, current + 0.18))
            time.sleep(0.18)
            self._servo.value = FILL_VALUE
            time.sleep(0.18)
            return True
        except Exception:
            return False

    def close(self) -> None:
        try:
            self._servo.value = FILL_VALUE
        finally:
            self._servo.close()


class PiServoBank:
    """Four hopper-gate servos. dispense(food) moves only that food's servo."""

    def __init__(self, gpio_by_food: dict | None = None):
        pins = servo_gpio_map({"servo_gpio": gpio_by_food} if gpio_by_food else None)
        self.gpio_by_food = pins
        self._servos: dict[str, PiServo] = {}
        try:
            for food, gpio in pins.items():
                self._servos[food] = PiServo(gpio=gpio)
        except Exception:
            self.close()
            raise

    def dispense(self, food: str) -> bool:
        servo = self._servos.get(food)
        if servo is None:
            return False
        return servo.dispense(food)

    def nudge(self) -> bool:
        ok = True
        for servo in self._servos.values():
            ok = bool(servo.nudge()) and ok
        return ok

    def close(self) -> None:
        while self._servos:
            _food, servo = self._servos.popitem()
            try:
                servo.close()
            except Exception:
                pass
