"""CRFD-47: sound flags, spin_ms 0 pay, pay_food, and play flags."""

from __future__ import annotations

import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import SOUND_FLAGS, normalize_settings, operator_settings  # noqa: E402
from mocks.button_servo import MockButton, MockServo  # noqa: E402
from slot_game.round import RoundController  # noqa: E402
from slot_game.stock import Stock  # noqa: E402


class StubDisplay:
    def __init__(self):
        self.calls = []
        self.spin_calls = 0

    def show_idle(self, grid, stock, stopped):
        self.calls.append(("idle", stopped))

    def show_spin(self, frame_state):
        self.spin_calls += 1
        self.calls.append(("spin",))

    def show_win(self, grid, winning_lines):
        self.calls.append(("win",))

    def show_win_popup(self, grid, winning_lines):
        self.calls.append(("popup",))

    def show_lose(self, grid):
        self.calls.append(("lose",))

    def show_out_of_food(self, emphasize):
        self.calls.append(("out_of_food", emphasize))

    def set_rolls(self, left, total):
        self.calls.append(("set_rolls", left, total))

    def show_rolls(self, counted):
        self.calls.append(("rolls", counted))

    def show_start(self, progress, grid, stock):
        self.calls.append(("start", progress))

    def show_end(self, progress):
        self.calls.append(("end", progress))

    def close(self):
        return None


class StubAudio:
    def __init__(self):
        self.cues = []

    def play(self, cue):
        self.cues.append(cue)

    def play_ticks(self, times):
        self.cues.append("spin")

    def stop(self, cue=None):
        self.cues.append(("stop", cue))


LOSE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["blueberries", "grapes", "mealworms"],
    ["grapes", "mealworms", "peanuts"],
]


def _config(**overrides):
    cfg = {
        "starting_stock": 5,
        "total_reward_cutoff": 20,
        "roll_limit": 8,
        "foods": ["peanuts", "blueberries", "grapes", "mealworms"],
        "spin_ms": 0,
        "column_stop_gap_ms": 0,
        "debounce_ms": 0,
        "win_rate": 0,
        "button_action": "slot",
        "pay_food": "peanuts",
        "play_start": True,
        "play_count": True,
        "play_end": True,
    }
    cfg.update({key: True for key in SOUND_FLAGS})
    cfg.update(overrides)
    return cfg


def _controller(cfg):
    display = StubDisplay()
    audio = StubAudio()
    button = MockButton(debounce_ms=0)
    servo = MockServo()
    stock = Stock(cfg["starting_stock"], cfg["total_reward_cutoff"], cfg["foods"])
    ctrl = RoundController(
        cfg,
        stock=stock,
        display=display,
        audio=audio,
        button=button,
        servo=servo,
    )
    return ctrl, display, audio, button, servo


def _play(ctrl, button, grid=None):
    if grid is not None:
        ctrl.force_next_grid(grid)
    button.queue_press()
    ctrl.tick()


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    settings = operator_settings({})
    check("default button_action slot", settings["button_action"] == "slot")
    check("default pay_food peanuts", settings["pay_food"] == "peanuts")
    check("default play flags on", all(settings[key] is True for key in ("play_start", "play_count", "play_end")))
    check("default sound flags on", all(settings[key] is True for key in SOUND_FLAGS))

    saved = normalize_settings({"spin_ms": 0, "button_action": "pay", "pay_food": "grapes"})
    check("spin_ms 0 accepted", saved["spin_ms"] == 0, str(saved.get("spin_ms")))
    check("pay action stored", saved["button_action"] == "pay")
    check("pay_food stored", saved["pay_food"] == "grapes")

    try:
        normalize_settings({"button_action": "feed"})
        check("reject unknown button_action", False)
    except ValueError:
        check("reject unknown button_action", True)

    with tempfile.TemporaryDirectory():
        cfg = _config(sound_lose=False, sound_spin=False, sound_win=False)
        ctrl, display, audio, button, servo = _controller(cfg)
        _play(ctrl, button, LOSE_GRID)
        check("muted lose stays silent", "lose" not in audio.cues, str(audio.cues))
        check("muted spin stays silent", "spin" not in audio.cues, str(audio.cues))
        check("column stop still plays", "column_stop" in audio.cues, str(audio.cues))

        cfg = _config(button_action="pay", pay_food="grapes", spin_ms=0, play_count=False)
        ctrl, display, audio, button, servo = _controller(cfg)
        before = ctrl.stock.remaining()["grapes"]
        _play(ctrl, button)
        check("pay skips the spin", display.spin_calls == 0, str(display.spin_calls))
        check("pay drops pay_food", servo.dispenses == ["grapes"], str(servo.dispenses))
        check("pay uses pay_food stock", ctrl.stock.remaining()["grapes"] == before - 1)
        check("pay plays drop", "drop" in audio.cues, str(audio.cues))
        check("pay_count off skips count", "count" not in audio.cues, str(audio.cues))

        cfg = _config(button_action="none")
        ctrl, display, audio, button, servo = _controller(cfg)
        _play(ctrl, button, LOSE_GRID)
        check("none ignores the press", ctrl.rounds_played == 0 and servo.dispenses == [])

        cfg = _config(play_start=False, play_count=False, play_end=False, roll_limit=1)
        ctrl, display, audio, button, servo = _controller(cfg)
        ctrl.start_session()
        check("play_start off skips start", "start" not in audio.cues, str(audio.cues))
        check("play_count off skips boot count", "count" not in audio.cues, str(audio.cues))
        _play(ctrl, button, LOSE_GRID)
        check("play_end off skips end sound", "end" not in audio.cues, str(audio.cues))
        check("last roll still stops", ctrl.state == "stopped", ctrl.state)

        cfg = _config(mute=True)
        # Mute is handled by the audio backend; flags still decide whether play() is called.
        ctrl, display, audio, button, servo = _controller(_config(sound_drop=False, button_action="pay"))
        _play(ctrl, button)
        check("sound_drop off skips drop", "drop" not in audio.cues, str(audio.cues))
        check("pay still dispenses with drop muted", servo.dispenses == ["peanuts"], str(servo.dispenses))

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
