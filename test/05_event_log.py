"""R-8.12: JSONL event log records round results and locked/stopped presses."""

from __future__ import annotations

import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from mocks.button_servo import MockButton, MockServo  # noqa: E402
from config import default_config  # noqa: E402
from slot_game.log import EventLog  # noqa: E402
from slot_game.round import RoundController  # noqa: E402
from slot_game.stock import Stock  # noqa: E402

REQUIRED_FIELDS = (
    "timestamp",
    "event_type",
    "grid",
    "winning_lines",
    "foods_dispensed",
    "remaining_stock",
    "total_rewards",
    "locked_press",
    "stopped_press",
)


class StubDisplay:
    def show_idle(self, grid, stock, stopped):
        return None

    def show_spin(self, frame_state):
        return None

    def show_win(self, grid, winning_lines):
        return None

    def show_win_popup(self, grid, winning_lines):
        return None

    def show_lose(self, grid):
        return None

    def show_out_of_food(self, emphasize):
        return None

    def set_rolls(self, left, total):
        return None

    def show_rolls(self, counted):
        return None

    def show_start(self, progress, grid, stock):
        return None

    def show_end(self, progress):
        return None

    def close(self):
        return None


class StubAudio:
    def play(self, cue):
        return None

    def play_ticks(self, times):
        return None

    def stop(self, cue=None):
        return None


def _read_events(path: Path) -> list[dict]:
    events = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            events.append(json.loads(line))
    return events


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "logs" / "events.jsonl"
        log = EventLog(path)
        written = log.write(
            "round_win",
            grid=[["peanuts", "peanuts", "peanuts"]],
            winning_lines=[{"kind": "row", "index": 0, "food": "peanuts"}],
            foods_dispensed=["peanuts"],
            remaining_stock={"peanuts": 4},
            total_rewards=1,
        )
        check("write returns event", written["event_type"] == "round_win")
        events = _read_events(path)
        check("one jsonl line", len(events) == 1, str(len(events)))
        for field in REQUIRED_FIELDS:
            check(f"field {field}", field in events[0], str(events[0].keys()))

        cfg = default_config()
        cfg.update({"spin_ms": 0, "column_stop_gap_ms": 0, "debounce_ms": 0})
        button = MockButton(debounce_ms=0)
        servo = MockServo()
        stock = Stock(5, 10)
        ctrl = RoundController(
            cfg,
            stock=stock,
            display=StubDisplay(),
            audio=StubAudio(),
            button=button,
            servo=servo,
            log=log,
        )
        ctrl.force_next_grid(
            [
                ["grapes", "grapes", "grapes"],
                ["peanuts", "blueberries", "mealworms"],
                ["mealworms", "peanuts", "blueberries"],
            ]
        )
        button.queue_press()
        button.queue_press()
        ctrl.tick()
        events = _read_events(path)
        types = [e["event_type"] for e in events]
        check("win logged", "round_win" in types, str(types))
        check("dispense logged", "dispense" in types, str(types))
        check("locked press logged", "locked_press" in types, str(types))
        locked = next(e for e in events if e["event_type"] == "locked_press")
        check("locked_press flag", locked["locked_press"] is True)
        win = [e for e in events if e["event_type"] == "round_win"][-1]
        check("win grid recorded", win["grid"][0] == ["grapes", "grapes", "grapes"])
        check("win foods dispensed", win["foods_dispensed"] == ["grapes"])
        check("win remaining stock", win["remaining_stock"]["grapes"] == 4)
        check("win total rewards", win["total_rewards"] == 1)

        stock.apply_dispense("peanuts")
        stock.apply_dispense("blueberries")
        stock.apply_dispense("mealworms")
        stock.apply_dispense("peanuts")
        # Drive cutoff with remaining awards through the controller.
        stock.cutoff = 1
        ctrl.stock = stock
        ctrl.state = "stopped"
        button.queue_press()
        ctrl.tick()
        events = _read_events(path)
        stopped = [e for e in events if e["event_type"] == "stopped_press"]
        check("stopped press logged", len(stopped) >= 1, str([e["event_type"] for e in events]))
        if stopped:
            check("stopped_press flag", stopped[-1]["stopped_press"] is True)
            for field in REQUIRED_FIELDS:
                check(f"stopped field {field}", field in stopped[-1])

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
