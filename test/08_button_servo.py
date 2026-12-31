"""Mock button debounce, mock servo dispenses, Pi devices fail clearly on Windows."""

from __future__ import annotations

import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from hardware import create_hardware  # noqa: E402
from mocks.button_servo import MockButton, MockServo  # noqa: E402
from pi.button_servo import PiButton, PiServo, PiServoBank, servo_gpio_map  # noqa: E402
from config import default_config  # noqa: E402


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    button = MockButton(debounce_ms=0)
    check("no press", button.poll_press() is False)
    button.queue_press()
    check("scripted press", button.poll_press() is True)
    check("press consumed", button.poll_press() is False)

    debounced = MockButton(debounce_ms=50)
    debounced.queue_press()
    debounced.queue_press()
    first = debounced.poll_press()
    second = debounced.poll_press()
    check("debounce accepts first", first is True)
    check("debounce rejects bounce", second is False)
    # The Windows clock moves in ~16 ms steps, so leave room past the 50 ms window.
    time.sleep(0.1)
    debounced.queue_press()
    check("debounce accepts after window", debounced.poll_press() is True)

    servo = MockServo()
    check("dispense peanuts", servo.dispense("peanuts") is True)
    check("dispense grapes", servo.dispense("grapes") is True)
    check("records dispenses", servo.dispenses == ["peanuts", "grapes"], str(servo.dispenses))
    servo.fail_next = True
    check("fail_next returns False", servo.dispense("blueberries") is False)
    check("failed dispense not recorded", servo.dispenses == ["peanuts", "grapes"])
    check("fail_next clears", servo.dispense("blueberries") is True)

    cfg = default_config()
    devices = create_hardware(cfg, mock=True)
    check("mock button type", isinstance(devices.button, MockButton))
    check("mock servo type", isinstance(devices.servo, MockServo))
    devices.button.queue_press()
    check("factory button works", devices.button.poll_press() is True)
    check("factory servo works", devices.servo.dispense("mealworms") is True)

    pi_button_error = None
    try:
        PiButton(gpio=cfg["button_gpio"], debounce_ms=cfg["debounce_ms"])
    except RuntimeError as exc:
        pi_button_error = str(exc)
    except Exception as exc:  # pragma: no cover - unexpected
        pi_button_error = f"unexpected {type(exc).__name__}: {exc}"
    check(
        "PiButton missing gpiozero is clear",
        pi_button_error is not None and "gpiozero" in pi_button_error.lower(),
        str(pi_button_error),
    )

    pins = servo_gpio_map(cfg)
    check("peanuts servo gpio", pins["peanuts"] == 12, str(pins))
    check("blueberries servo gpio", pins["blueberries"] == 13, str(pins))
    check("grapes servo gpio", pins["grapes"] == 16, str(pins))
    check("mealworms servo gpio", pins["mealworms"] == 20, str(pins))

    pi_servo_error = None
    try:
        PiServo(gpio=pins["peanuts"])
    except RuntimeError as exc:
        pi_servo_error = str(exc)
    except Exception as exc:  # pragma: no cover
        pi_servo_error = f"unexpected {type(exc).__name__}: {exc}"
    check(
        "PiServo missing gpiozero is clear",
        pi_servo_error is not None and "gpiozero" in pi_servo_error.lower(),
        str(pi_servo_error),
    )

    pi_bank_error = None
    try:
        PiServoBank(gpio_by_food=pins)
    except RuntimeError as exc:
        pi_bank_error = str(exc)
    except Exception as exc:  # pragma: no cover
        pi_bank_error = f"unexpected {type(exc).__name__}: {exc}"
    check(
        "PiServoBank missing gpiozero is clear",
        pi_bank_error is not None and "gpiozero" in pi_bank_error.lower(),
        str(pi_bank_error),
    )

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
