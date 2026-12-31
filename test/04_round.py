"""TP-05/06/08/11/12/13/14/15: round controller with mock devices."""

from __future__ import annotations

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


class StubDisplay:
    def __init__(self):
        self.calls = []
        self.spin_calls = 0

    def show_idle(self, grid, stock, stopped):
        self.calls.append(("idle", stopped, [row[:] for row in grid], dict(stock)))

    def show_spin(self, frame_state):
        self.spin_calls += 1
        self.calls.append(("spin", frame_state))

    def show_win(self, grid, winning_lines):
        self.calls.append(("win", [row[:] for row in grid], list(winning_lines)))

    def show_win_popup(self, grid, winning_lines):
        self.calls.append(("popup", [row[:] for row in grid], list(winning_lines)))

    def show_lose(self, grid):
        self.calls.append(("lose", [row[:] for row in grid]))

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
DIAGONAL_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["blueberries", "peanuts", "mealworms"],
    ["grapes", "mealworms", "peanuts"],
]
ROW_GRID = [
    ["peanuts", "peanuts", "peanuts"],
    ["blueberries", "grapes", "mealworms"],
    ["grapes", "mealworms", "blueberries"],
]
COL_GRID = [
    ["grapes", "peanuts", "blueberries"],
    ["grapes", "blueberries", "mealworms"],
    ["grapes", "mealworms", "peanuts"],
]
MULTI_GRID = [
    ["peanuts", "peanuts", "peanuts"],
    ["grapes", "grapes", "grapes"],
    ["blueberries", "mealworms", "blueberries"],
]


def _config(**overrides):
    cfg = default_config()
    cfg.update(
        {
            "spin_ms": 0,
            "column_stop_gap_ms": 0,
            "debounce_ms": 0,
            "win_rate": 0,
            "roll_limit": 100,
        }
    )
    cfg.update(overrides)
    return cfg


def _controller(tmpdir, stock=None, **cfg_overrides):
    cfg = _config(**cfg_overrides)
    display = StubDisplay()
    audio = StubAudio()
    button = MockButton(debounce_ms=0)
    servo = MockServo()
    log = EventLog(Path(tmpdir) / "events.jsonl")
    ctrl = RoundController(
        cfg,
        stock=stock or Stock(cfg["starting_stock"], cfg["total_reward_cutoff"], cfg["foods"]),
        display=display,
        audio=audio,
        button=button,
        servo=servo,
        log=log,
    )
    return ctrl, display, audio, button, servo, log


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

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp)
        idle_spins = display.spin_calls
        check("starts idle", ctrl.state == "idle", ctrl.state)
        check("idle columns stay still", idle_spins == 0)
        check("idle shown", any(c[0] == "idle" for c in display.calls))

        _play(ctrl, button, ROW_GRID)
        check("row win state returns idle", ctrl.state == "idle", ctrl.state)
        check("row win highlighted", any(c[0] == "win" for c in display.calls))
        shown = [c[0] for c in display.calls]
        check("highlight then popup", shown[shown.index("win") + 1] == "popup", str(shown))
        win_call = next(c for c in display.calls if c[0] == "win")
        check("row win line", any(w["kind"] == "row" and w["index"] == 0 for w in win_call[2]))
        check("row win dispensed peanuts", servo.dispenses == ["peanuts"], str(servo.dispenses))
        check("row win stock", ctrl.stock.remaining()["peanuts"] == ctrl.stock.starting_stock - 1)
        check("win sound", "win" in audio.cues)
        check("no lose sound on a win", "lose" not in audio.cues)
        check("drop sound", "drop" in audio.cues)
        check("spin sound", "spin" in audio.cues)
        check("column stop sounds", audio.cues.count("column_stop") == 3, str(audio.cues))

        for row in (1, 2):
            grid = [
                ["blueberries", "grapes", "mealworms"],
                ["grapes", "mealworms", "blueberries"],
                ["mealworms", "blueberries", "grapes"],
            ]
            grid[row] = ["mealworms", "mealworms", "mealworms"]
            before = list(servo.dispenses)
            _play(ctrl, button, grid)
            check(f"row {row} dispensed", servo.dispenses[len(before) :] == ["mealworms"])

        for col in range(3):
            grid = [
                ["peanuts", "blueberries", "mealworms"],
                ["blueberries", "mealworms", "peanuts"],
                ["mealworms", "peanuts", "blueberries"],
            ]
            for r in range(3):
                grid[r][col] = "grapes"
            before = list(servo.dispenses)
            _play(ctrl, button, grid)
            check(f"col {col} dispensed grapes", servo.dispenses[len(before) :] == ["grapes"])

        before_stock = ctrl.stock.remaining()
        before_total = ctrl.stock.total_rewards
        before_disp = list(servo.dispenses)
        _play(ctrl, button, DIAGONAL_GRID)
        check("diagonal is lose", any(c[0] == "lose" for c in display.calls))
        check("diagonal no dispense", servo.dispenses == before_disp)
        check("diagonal stock unchanged", ctrl.stock.remaining() == before_stock)
        check("diagonal total unchanged", ctrl.stock.total_rewards == before_total)

        before_stock = ctrl.stock.remaining()
        before_disp = list(servo.dispenses)
        audio.cues.clear()
        _play(ctrl, button, LOSE_GRID)
        check("lose sound once, no win sound", audio.cues.count("lose") == 1 and "win" not in audio.cues, str(audio.cues))
        check("lose no dispense", servo.dispenses == before_disp)
        check("lose stock unchanged", ctrl.stock.remaining() == before_stock)

        before_total = ctrl.stock.total_rewards
        before_peanuts = ctrl.stock.remaining()["peanuts"]
        before_grapes = ctrl.stock.remaining()["grapes"]
        _play(ctrl, button, MULTI_GRID)
        check("multi dispensed both", servo.dispenses[-2:] == ["peanuts", "grapes"], str(servo.dispenses))
        check("multi peanuts stock", ctrl.stock.remaining()["peanuts"] == before_peanuts - 1)
        check("multi grapes stock", ctrl.stock.remaining()["grapes"] == before_grapes - 1)
        check("multi total +2", ctrl.stock.total_rewards == before_total + 2)
        win_calls = [c for c in display.calls if c[0] == "win"]
        last_win = win_calls[-1][2]
        check("multi two lines highlighted", len(last_win) >= 2, str(last_win))

    with tempfile.TemporaryDirectory() as tmp:
        stock = Stock(starting_stock=5, cutoff=20)
        ctrl, display, audio, button, servo, log = _controller(
            tmp, stock=stock, total_reward_cutoff=20
        )
        mealworm_row = [
            ["mealworms", "mealworms", "mealworms"],
            ["peanuts", "grapes", "blueberries"],
            ["grapes", "blueberries", "peanuts"],
        ]
        for n in range(1, 6):
            _play(ctrl, button, mealworm_row)
            check(
                f"mealworms remaining after {n}",
                ctrl.stock.remaining()["mealworms"] == 5 - n,
                str(ctrl.stock.remaining()),
            )
        check("five mealworm dispenses", servo.dispenses == ["mealworms"] * 5, str(servo.dispenses))
        check("empty mealworms keeps playing", ctrl.state == "idle", ctrl.state)

        ctrl.win_rate = 50
        display.calls.clear()
        for _ in range(4):
            _play(ctrl, button)
        spins = [c[1] for c in display.calls if c[0] == "spin"]
        check("spins without mealworms", len(spins) == 16, str(len(spins)))
        check("mealworms never land", all("mealworms" not in row for s in spins for row in s["grid"]))
        check("mealworms never roll past", all("mealworms" not in s.get("foods", ()) for s in spins))
        _play(ctrl, button, mealworm_row)
        check("unpayable forced grid ignored", all("mealworms" not in row for row in ctrl.grid))

    with tempfile.TemporaryDirectory() as tmp:
        stock = Stock(starting_stock=1, cutoff=20)
        ctrl, display, audio, button, servo, log = _controller(
            tmp, stock=stock, total_reward_cutoff=20, win_rate=100
        )
        for _ in range(12):
            if ctrl.state != "idle":
                break
            _play(ctrl, button)
        check("never dispenses an empty food", len(set(servo.dispenses)) == len(servo.dispenses), str(servo.dispenses))
        check("stops when no foods remain", ctrl.state == "stopped", ctrl.state)
        check("no servings left", all(count == 0 for count in ctrl.stock.remaining().values()), str(ctrl.stock.remaining()))

    with tempfile.TemporaryDirectory() as tmp:
        stock = Stock(starting_stock=1, cutoff=20, foods=("peanuts",))
        ctrl, display, audio, button, servo, log = _controller(
            tmp, stock=stock, foods=["peanuts"], total_reward_cutoff=20, win_rate=100
        )
        check("peanuts-only session starts idle", ctrl.state == "idle", ctrl.state)
        _play(ctrl, button)
        check("peanuts-only keeps playing after a win", ctrl.state == "stopped" or ctrl.stock.remaining()["peanuts"] == 0, ctrl.state)
        check("peanuts-only can dispense", servo.dispenses == ["peanuts"], str(servo.dispenses))
        check("stopped idle shows out of food", any(c[0] == "out_of_food" for c in display.calls))

        before_stock = ctrl.stock.remaining()
        before = list(servo.dispenses)
        display.spin_calls = 0
        audio.cues.clear()
        display.calls.clear()
        button.queue_press()
        ctrl.tick()
        check("stopped press no spin", display.spin_calls == 0)
        check("stopped press no dispense", servo.dispenses == before)
        check("stopped press emphasizes", ("out_of_food", True) in display.calls)
        check("stopped press sound", "out_of_food" in audio.cues)
        check("stopped press stock unchanged", ctrl.stock.remaining() == before_stock)

        button.queue_press()
        ctrl.tick()
        check("second stopped press still no dispense", servo.dispenses == before)

    with tempfile.TemporaryDirectory() as tmp:
        stock = Stock(starting_stock=5, cutoff=2)
        ctrl, display, audio, button, servo, log = _controller(
            tmp, stock=stock, total_reward_cutoff=2
        )
        peanut_row = [
            ["peanuts", "peanuts", "peanuts"],
            ["blueberries", "grapes", "mealworms"],
            ["grapes", "mealworms", "blueberries"],
        ]
        grape_row = [
            ["grapes", "grapes", "grapes"],
            ["peanuts", "blueberries", "mealworms"],
            ["mealworms", "peanuts", "blueberries"],
        ]
        _play(ctrl, button, peanut_row)
        _play(ctrl, button, grape_row)
        check("cutoff total 2", ctrl.stock.total_rewards == 2)
        check("cutoff food remains", all(v > 0 for v in ctrl.stock.remaining().values()))
        check("cutoff stopped", ctrl.state == "stopped", ctrl.state)
        before = list(servo.dispenses)
        display.calls.clear()
        audio.cues.clear()
        button.queue_press()
        ctrl.tick()
        check("cutoff press no dispense", servo.dispenses == before)
        check("cutoff press out of food", ("out_of_food", True) in display.calls)

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp, total_reward_cutoff=1)
        _play(ctrl, button, MULTI_GRID)
        check("double win pays in full past the cutoff", servo.dispenses == ["peanuts", "grapes"], str(servo.dispenses))
        check("then the cutoff stops", ctrl.state == "stopped", ctrl.state)

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp)
        ctrl.force_next_grid(ROW_GRID)
        button.queue_press()
        button.queue_press()
        button.queue_press()
        ctrl.tick()
        check("busy did not start second round", ctrl.rounds_played == 1, str(ctrl.rounds_played))
        check("busy sound played", audio.cues.count("busy") >= 2, str(audio.cues))
        check("win still one serving", servo.dispenses == ["peanuts"], str(servo.dispenses))
        check("back to idle after round", ctrl.state == "idle", ctrl.state)
        button.queue_press()
        ctrl.force_next_grid(LOSE_GRID)
        ctrl.tick()
        check("later press starts new round", ctrl.rounds_played == 2, str(ctrl.rounds_played))

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp, roll_limit=3)
        ctrl.start_session()
        check("start sound, then a count per roll", audio.cues == ["start"] + ["count"] * 3, str(audio.cues))
        shown = [c for c in display.calls if c[0] in ("start", "rolls")]
        check("start screen, then coins", shown == [("start", 1.0), ("rolls", 1), ("rolls", 2), ("rolls", 3)], str(shown))
        check("idle after the count", ctrl.state == "idle" and display.calls[-1][0] == "idle", ctrl.state)

        audio.cues.clear()
        display.calls.clear()
        _play(ctrl, button, LOSE_GRID)
        check("a roll is used up", ctrl.rolls_left == 2, str(ctrl.rolls_left))
        order = [c[0] for c in display.calls]
        check("counter drops before the spin", display.calls[0] == ("set_rolls", 2, 3), str(display.calls[0]))
        check("recount before unlocking", order[-3:] == ["rolls", "rolls", "idle"], str(order))
        check("one count sound per roll left", audio.cues.count("count") == 2, str(audio.cues))
        check("no ending yet", "end" not in audio.cues)

        _play(ctrl, button, LOSE_GRID)
        audio.cues.clear()
        display.calls.clear()
        _play(ctrl, button, LOSE_GRID)
        check("last roll ends the session", ctrl.state == "stopped" and ctrl.rolls_left == 0, ctrl.state)
        check("end sound after the result", audio.cues[-2:] == ["lose", "end"], str(audio.cues))
        check("rests on the end screen", display.calls[-1] == ("end", 1.0), str(display.calls[-1]))
        display.calls.clear()
        _play(ctrl, button)
        check("no roll after the end", ctrl.rounds_played == 3, str(ctrl.rounds_played))
        check("late press keeps the end screen", display.calls == [("end", 1.0)], str(display.calls))

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp, roll_limit=5, total_reward_cutoff=1)
        presses = []
        ctrl.on_wait = lambda: ctrl.state == "counting" and not presses and presses.append(button.queue_press())
        _play(ctrl, button, LOSE_GRID)
        check("button locked while counting", len(presses) == 1 and ctrl.rounds_played == 1)
        check("count is not interrupted by a busy sound", "busy" not in audio.cues, str(audio.cues))
        logged = (Path(tmp) / "events.jsonl").read_text(encoding="utf-8")
        check("press during the count is logged", '"locked_press": true' in logged)
        _play(ctrl, button, ROW_GRID)
        check("reward cutoff also plays the ending", "end" in audio.cues and ctrl.state == "stopped", str(audio.cues))
        check("cutoff rests on out of food", display.calls[-1] == ("out_of_food", False), str(display.calls[-1]))

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp, lock_during_sound=True)
        ctrl._play("busy")
        audio.cues.clear()
        _play(ctrl, button, LOSE_GRID)
        check("button locked during a sound", ctrl.rounds_played == 0 and audio.cues == [], str(audio.cues))
        ctrl._sound_until = 0.0
        _play(ctrl, button, LOSE_GRID)
        check("button works after the sound", ctrl.rounds_played == 1 and not ctrl._sounding())

    with tempfile.TemporaryDirectory() as tmp:
        ctrl, display, audio, button, servo, log = _controller(tmp)
        servo.fail_next = True
        _play(ctrl, button, ROW_GRID)
        check("failed dispense not recorded", servo.dispenses == [])
        check("failed dispense stock unchanged", ctrl.stock.remaining()["peanuts"] == ctrl.stock.starting_stock)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
