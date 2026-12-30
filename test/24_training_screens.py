"""CRFD-56: Tray and Button Pay show one large food, slot still shows reels."""

from __future__ import annotations

import os
import sys
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

from mocks.button_servo import MockButton, MockServo  # noqa: E402
from mocks.display import MockDisplay  # noqa: E402
from slot_game.round import RoundController  # noqa: E402
from slot_game.stock import Stock  # noqa: E402


def _config(**overrides) -> dict:
    cfg = {
        "starting_stock": 4,
        "foods": ["peanuts"],
        "total_reward_cutoff": 20,
        "roll_limit": 3,
        "win_rate": 100,
        "spin_ms": 0,
        "column_stop_gap_ms": 0,
        "result_hold_ms": 0,
        "start_ms": 0,
        "end_ms": 0,
        "roll_count_step_ms": 0,
        "roll_count_hold_ms": 0,
        "headless": True,
        "button_action": "slot",
        "pay_food": "peanuts",
        "play_start": False,
        "play_count": False,
        "play_end": False,
    }
    cfg.update(overrides)
    return cfg


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    tray = MockDisplay({"headless": True, "display_width": 320, "display_height": 240}, headless=True)
    tray_ctrl = RoundController(
        _config(button_action="none", pay_food="blueberries"),
        stock=Stock(starting_stock=4, cutoff=20, foods=["peanuts"]),
        display=tray,
        button=MockButton(),
        servo=MockServo(),
    )
    tray_ctrl.start_session()
    check("tray idle state", tray.last_state == "tray", str(tray.last_state))
    check("tray idle food", tray.renderer.last_food == "blueberries", str(tray.renderer.last_food))
    idle_hash = tray.snapshot_hash()
    tray_ctrl.button.queue_press()
    tray_ctrl.tick()
    check("tray ignores press", tray_ctrl.rounds_played == 0 and tray.last_state == "tray")
    check("tray stays still", tray.snapshot_hash() == idle_hash)
    tray.close()

    pay = MockDisplay({"headless": True, "display_width": 320, "display_height": 240}, headless=True)
    button = MockButton()
    servo = MockServo()
    pay_ctrl = RoundController(
        _config(button_action="pay", pay_food="grapes", foods=["grapes"]),
        stock=Stock(starting_stock=4, cutoff=20, foods=["grapes"]),
        display=pay,
        button=button,
        servo=servo,
    )
    pay_ctrl.start_session()
    check("pay idle state", pay.last_state == "pay_idle", str(pay.last_state))
    check("pay idle food", pay.renderer.last_food == "grapes", str(pay.renderer.last_food))
    idle_hash = pay.snapshot_hash()
    pay.show_pay("grapes", 1.0)
    check("pay flash differs", pay.last_state == "pay" and pay.snapshot_hash() != idle_hash)
    pay_ctrl.start_session()
    button.queue_press()
    pay_ctrl.tick()
    check("pay drops", servo.dispenses == ["grapes"], str(servo.dispenses))
    check("pay returns idle", pay.last_state == "pay_idle", str(pay.last_state))
    pay.close()

    slot = MockDisplay({"headless": True, "display_width": 320, "display_height": 240}, headless=True)
    slot_ctrl = RoundController(
        _config(button_action="slot"),
        stock=Stock(starting_stock=4, cutoff=20, foods=["peanuts"]),
        display=slot,
        button=MockButton(),
        servo=MockServo(),
    )
    slot_ctrl.start_session()
    check("slot idle state", slot.last_state == "idle", str(slot.last_state))
    check("slot still has a grid", slot.last_grid is not None)
    slot.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
