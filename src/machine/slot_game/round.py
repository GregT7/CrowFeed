"""Hardware-agnostic round controller for the CrowFeed slot."""

from __future__ import annotations

import random
import time
from typing import Optional

from slot_game import timeline
from slot_game.reels import spin_tick_times
from slot_game.sounds import cue_seconds
from config import PLAY_FLAGS, SOUND_FLAGS
from slot_game.slot import BLANK, FOODS, detect_wins, force_grid, generate_grid, is_payable, reel_symbols
from slot_game.stock import Stock
from slot_game.timeline import MAX_ROLL_COINS


class _NullDisplay:
    def show_idle(self, grid, stock, stopped) -> None:
        return None

    def show_spin(self, frame_state) -> None:
        return None

    def show_win(self, grid, winning_lines) -> None:
        return None

    def show_win_popup(self, grid, winning_lines) -> None:
        return None

    def show_lose(self, grid) -> None:
        return None

    def show_out_of_food(self, emphasize) -> None:
        return None

    def set_rolls(self, left, total) -> None:
        return None

    def show_rolls(self, counted) -> None:
        return None

    def show_start(self, progress, grid, stock) -> None:
        return None

    def show_end(self, progress) -> None:
        return None

    def show_tray(self, food) -> None:
        return None

    def show_pay(self, food, progress=0.0) -> None:
        return None

    def close(self) -> None:
        return None


class _NullAudio:
    def play(self, cue) -> None:
        return None

    def play_ticks(self, times) -> None:
        return None

    def stop(self, cue=None) -> None:
        return None


class _NullLog:
    def write(self, event_type, **kwargs):
        return None

    def close(self) -> None:
        return None


def _feed_drops(food, count: int = 1) -> list[tuple[str, int]]:
    """Normalize Feed Now input into (food, count) pairs."""
    if isinstance(food, dict):
        if food.get("drops"):
            items = food["drops"]
        elif food.get("foods"):
            counts = food.get("counts") if isinstance(food.get("counts"), dict) else {}
            items = [{"food": name, "count": counts.get(name, food.get("count", 1))} for name in food["foods"]]
        else:
            items = [{"food": food.get("food", "peanuts"), "count": food.get("count", count)}]
    elif isinstance(food, (list, tuple)):
        items = food
    else:
        items = [{"food": food, "count": count}]
    drops = []
    for item in items:
        if isinstance(item, dict):
            name = str(item.get("food") or "")
            n = int(item.get("count", 1))
        else:
            name = str(item)
            n = 1
        if name not in FOODS:
            raise ValueError(f"unknown food: {name}")
        if n < 1:
            raise ValueError("count must be at least 1")
        drops.append((name, n))
    if not drops:
        raise ValueError("no food to drop")
    return drops


class RoundController:
    """Runs a session of rolls, from the start animation to the end one.

    The button only works in "idle" and "stopped". Every other state is busy.
    """

    STATES = ("starting", "counting", "idle", "spinning", "win", "lose", "ending", "stopped")

    def __init__(
        self,
        config: dict,
        stock: Optional[Stock] = None,
        display=None,
        audio=None,
        button=None,
        servo=None,
        log=None,
        rng: Optional[random.Random] = None,
    ):
        self.config = config
        self.stock = stock or Stock(
            starting_stock=int(config.get("starting_stock", 10)),
            cutoff=int(config.get("total_reward_cutoff", 40)),
            foods=config.get("foods"),
        )
        self.display = display or _NullDisplay()
        self.audio = audio or _NullAudio()
        self.button = button
        self.servo = servo
        self.log = log or _NullLog()
        self.rng = rng if rng is not None else random.Random()
        self.win_rate = float(config.get("win_rate", 75))
        self.win_vertical = bool(config.get("win_vertical", True))
        self.win_horizontal = bool(config.get("win_horizontal", True))
        self.win_diagonal = bool(config.get("win_diagonal", False))
        self.button_action = str(config.get("button_action", "slot"))
        self.pay_food = str(config.get("pay_food", "peanuts"))
        self.play_start = bool(config.get("play_start", True))
        self.play_count = bool(config.get("play_count", True))
        self.play_end = bool(config.get("play_end", True))
        self.sound_flags = {key: bool(config.get(key, True)) for key in SOUND_FLAGS}
        self.spin_ms = int(config.get("spin_ms", 1800))
        self.column_stop_gap_ms = int(config.get("column_stop_gap_ms", 400))
        if "result_hold_ms" in config:
            self.result_hold_ms = int(config.get("result_hold_ms") or 0)
        else:
            # Bench tests set spin_ms=0 and should stay fast. Live runs hold
            # the lose screen long enough for a crow to see the result.
            self.result_hold_ms = 0 if self.spin_ms <= 0 else 6000
        # Beats of a win: reels stop, pause, highlight the line, then the popup.
        live = self.spin_ms > 0
        self.result_pause_ms = int(config.get("result_pause_ms", 2000)) if live else 0
        self.win_highlight_ms = int(config.get("win_highlight_ms", 6000)) if live else 0
        self.win_popup_ms = int(config.get("win_popup_ms", 10000)) if live else 0
        self.drop_gap_ms = int(config.get("drop_gap_ms", 2000)) if live else 0
        self.start_ms = int(config.get("start_ms", timeline.START_S * 1000)) if live else 0
        self.end_ms = int(config.get("end_ms", timeline.END_S * 1000)) if live else 0
        self.roll_count_step_ms = int(config.get("roll_count_step_ms", timeline.COUNT_STEP_S * 1000)) if live else 0
        self.roll_count_hold_ms = int(config.get("roll_count_hold_ms", timeline.COUNT_HOLD_S * 1000)) if live else 0
        self.lock_during_sound = bool(config.get("lock_during_sound", live))
        self._sound_until = 0.0
        self.feed_lock_s = float(config.get("feed_lock_s", 3.0))
        self._dropping = False
        self._drop_lock_until = 0.0
        self.roll_limit = max(0, int(config.get("roll_limit", 10)))
        self.rolls_left = self.roll_limit
        # Called while a round waits. The app uses it to keep handling window
        # events, or Windows freezes the slot window 5 seconds into a round.
        self.on_wait = None
        # Returns True when the window is closing, so waits can stop at once.
        self.should_stop = None
        self._forced_grid = None
        resting_stock = None if self.stock.is_stopped() else self.stock.remaining()
        self.grid = generate_grid(
            0,
            rng=self.rng,
            foods=self.stock.foods,
            stock=resting_stock,
            **self._win_rules(),
        )
        self.last_winning_lines: list[dict] = []
        self.last_foods_dispensed: list[str] = []
        self.rounds_played = 0
        self.state = "stopped" if self.is_stopped() else "idle"
        self.display.set_rolls(self.rolls_left, self.roll_limit)
        if not self.start_ms:
            self._show_resting()  # Otherwise start_session() draws first.

    def _win_rules(self) -> dict:
        return {
            "vertical": self.win_vertical,
            "horizontal": self.win_horizontal,
            "diagonal": self.win_diagonal,
        }

    def current_settings(self) -> dict:
        return {
            "win_rate": int(self.win_rate) if self.win_rate == int(self.win_rate) else self.win_rate,
            "foods": list(self.stock.foods),
            "win_vertical": self.win_vertical,
            "win_horizontal": self.win_horizontal,
            "win_diagonal": self.win_diagonal,
            "total_reward_cutoff": int(self.stock.cutoff),
            "roll_limit": int(self.roll_limit),
            "button_action": self.button_action,
            "pay_food": self.pay_food,
            "play_start": self.play_start,
            "play_count": self.play_count,
            "play_end": self.play_end,
            **self.sound_flags,
        }

    def apply_settings(self, settings: dict) -> dict:
        """Apply operator settings to this running session."""
        old_limit = self.roll_limit
        self.win_rate = float(settings["win_rate"])
        self.win_vertical = bool(settings["win_vertical"])
        self.win_horizontal = bool(settings["win_horizontal"])
        self.win_diagonal = bool(settings["win_diagonal"])
        self.stock.set_cutoff(int(settings["total_reward_cutoff"]))
        self.stock.set_foods(settings["foods"])
        self.roll_limit = max(1, int(settings["roll_limit"]))
        self.rolls_left = max(0, min(self.roll_limit, self.rolls_left + (self.roll_limit - old_limit)))
        if "button_action" in settings:
            self.button_action = str(settings["button_action"])
        if "pay_food" in settings:
            self.pay_food = str(settings["pay_food"])
        for key in PLAY_FLAGS:
            if key in settings:
                setattr(self, key, bool(settings[key]))
        for key in SOUND_FLAGS:
            if key in settings:
                self.sound_flags[key] = bool(settings[key])
        self.config.update(settings)
        for key in ("spin_ms", "column_stop_gap_ms", "result_pause_ms", "win_highlight_ms", "win_popup_ms"):
            if key in settings:
                setattr(self, key, int(settings[key]))
        if "mute" in settings:
            set_muted = getattr(self.audio, "set_muted", None)
            if callable(set_muted) and bool(settings["mute"]) != bool(getattr(self.audio, "muted", False)):
                set_muted(bool(settings["mute"]))
        self.display.set_rolls(self.rolls_left, self.roll_limit)
        if self.state in ("idle", "stopped"):
            if not self.stock.is_stopped():
                self.grid = generate_grid(
                    0,
                    rng=self.rng,
                    foods=self.stock.foods,
                    stock=self.stock.remaining(),
                    **self._win_rules(),
                )
            self._show_resting()
        return self.current_settings()

    def is_stopped(self) -> bool:
        return self.rolls_left <= 0 or self.stock.is_stopped()

    def start_session(self) -> None:
        """Boot: start animation and sound, then count out the rolls."""
        if not self.is_stopped():
            if self.play_start:
                self.state = "starting"
                self._play("start")
                stock = self.stock.remaining()
                self._animate(lambda progress: self.display.show_start(progress, self.grid, stock), self.start_ms)
                if self._stopping():
                    return
                self._wait_for_sound()
            if self.play_count:
                self._count_rolls()
                if self._stopping():
                    return
                self._wait_for_sound()
        if self._stopping():
            return
        self._show_resting()

    def snapshot(self) -> dict:
        """The session state needed to pick up where this game left off."""
        return {
            "stock": self.stock.remaining(),
            "loaded": self.stock.loaded(),
            "starting_stock": self.stock.starting_stock,
            "total_rewards": self.stock.total_rewards,
            "roll_limit": self.roll_limit,
            "rolls_left": self.rolls_left,
            "rounds_played": self.rounds_played,
            "grid": [list(row) for row in self.grid],
            "last_winning_lines": list(self.last_winning_lines),
            "last_foods_dispensed": list(self.last_foods_dispensed),
        }

    def restore(self, saved: dict) -> None:
        """Load a snapshot() from before a restart. Call resume_session() next."""
        self.stock.restore(
            saved.get("stock") or {},
            int(saved.get("total_rewards", 0)),
            saved.get("starting_stock"),
            saved.get("loaded"),
        )
        old_limit = int(saved.get("roll_limit", self.roll_limit))
        left = int(saved.get("rolls_left", self.rolls_left)) + (self.roll_limit - old_limit)
        self.rolls_left = max(0, min(self.roll_limit, left))
        self.rounds_played = max(0, int(saved.get("rounds_played", 0)))
        self.last_winning_lines = list(saved.get("last_winning_lines") or [])
        self.last_foods_dispensed = list(saved.get("last_foods_dispensed") or [])
        grid = force_grid(saved["grid"]) if saved.get("grid") else None
        allowed = set(self.stock.foods) | {BLANK}
        if grid is not None and all(food in allowed for row in grid for food in row):
            self.grid = grid
        elif not self.stock.is_stopped():
            self.grid = generate_grid(
                0,
                rng=self.rng,
                foods=self.stock.foods,
                stock=self.stock.remaining(),
                **self._win_rules(),
            )
        self.state = "stopped" if self.is_stopped() else "idle"
        self.display.set_rolls(self.rolls_left, self.roll_limit)

    def resume_session(self) -> None:
        """Show a restored session without the start animation."""
        self.display.set_rolls(self.rolls_left, self.roll_limit)
        self._show_resting()

    def feed_locked(self) -> bool:
        return self._dropping or time.monotonic() < self._drop_lock_until

    def _begin_drop(self) -> None:
        self._dropping = True

    def _end_drop(self) -> None:
        self._dropping = False
        self._drop_lock_until = time.monotonic() + max(0.0, self.feed_lock_s)

    def feed_now(self, food, count: int = 1) -> dict:
        """Drop servings from Live, without a spin or a roll.

        [food] may be one food name, or a list of names / {food, count} drops.
        """
        drops = _feed_drops(food, count)
        if self.feed_locked():
            first = drops[0][0] if drops else "peanuts"
            return {
                "ok": False,
                "food": first,
                "busy": True,
                "empty": False,
                "error": "busy",
                "remaining_stock": self.stock.remaining(),
            }
        dispensed: list[str] = []
        empty = False
        self._begin_drop()
        try:
            for name, n in drops:
                for _ in range(n):
                    remaining = self.stock.remaining().get(name, 0)
                    if remaining <= 0:
                        empty = True
                        self.display.show_out_of_food(True)
                        self._play("out_of_food")
                        self._log("feed_now", foods_dispensed=[], extra_food=name, empty=True)
                        continue
                    success = True
                    if self.servo is not None:
                        success = bool(self.servo.dispense(name))
                    if not success:
                        return {
                            "ok": False,
                            "food": name,
                            "foods": dispensed,
                            "empty": False,
                            "remaining_stock": self.stock.remaining(),
                        }
                    self._play("drop")
                    self.stock.apply_dispense(name)
                    dispensed.append(name)
                    self._log("feed_now", foods_dispensed=[name], extra_food=name, empty=False)
            self.last_foods_dispensed = list(dispensed)
            if self.state in ("idle", "stopped"):
                self._show_resting()
            first = drops[0][0] if drops else "peanuts"
            return {
                "ok": bool(dispensed) and not empty,
                "food": first if len(drops) == 1 else None,
                "foods": dispensed,
                "empty": empty and not dispensed,
                "remaining_stock": self.stock.remaining(),
            }
        finally:
            self._end_drop()

    def force_next_grid(self, grid) -> None:
        """Bench helper: the next round settles on this 3x3 grid, if stock can pay it."""
        self._forced_grid = force_grid(grid)

    def tick(self) -> None:
        """Poll the button once and handle a press if one is waiting."""
        if self.button is None:
            return
        if self.button.poll_press():
            self.on_press()

    def _sound_on(self, cue: str) -> bool:
        return bool(self.sound_flags.get(f"sound_{cue}", True))

    def _play(self, cue: str) -> None:
        if not self._sound_on(cue):
            return
        self.audio.play(cue)
        if self.lock_during_sound:
            self._sound_until = max(self._sound_until, time.monotonic() + cue_seconds(cue))

    def _sounding(self) -> bool:
        return time.monotonic() < self._sound_until

    def _wait_for_sound(self) -> None:
        """Keep the button locked until the last sound effect ends."""
        remaining = self._sound_until - time.monotonic()
        if remaining > 0:
            self._wait_and_poll(int(remaining * 1000) + 1)

    def on_press(self) -> None:
        if self.state not in ("idle", "stopped") or self._sounding():
            self._busy_press()
            return
        if self.state == "stopped" or self.is_stopped():
            self._stopped_press()
            return
        if self.button_action == "none":
            return
        if self.button_action == "pay":
            self._run_pay()
            return
        self._run_round()

    def close(self) -> None:
        for backend in (self.display, self.audio, self.button, self.servo, self.log):
            closer = getattr(backend, "close", None)
            if callable(closer):
                closer()

    def _show_resting(self) -> None:
        self.state = "stopped" if self.is_stopped() else "idle"
        if self._out_of_rolls_only():
            self.display.show_end(1.0)
            return
        stopped = self.stock.is_stopped()
        if stopped:
            self.display.show_idle(self.grid, self.stock.remaining(), stopped)
            self.display.show_out_of_food(False)
            return
        if self.button_action == "none" and hasattr(self.display, "show_tray"):
            self.display.show_tray(self.pay_food)
            return
        if self.button_action == "pay" and hasattr(self.display, "show_pay"):
            self.display.show_pay(self.pay_food, 0.0)
            return
        self.display.show_idle(self.grid, self.stock.remaining(), stopped)

    def _out_of_rolls_only(self) -> bool:
        """The rolls ran out but there is still food, so don't claim it is empty."""
        return self.rolls_left <= 0 and not self.stock.is_stopped()

    def _count_rolls(self) -> None:
        """Count out the rolls left, one coin and one sound each, before unlocking."""
        if not self.play_count:
            return
        self.state = "counting"
        first = 1 if self.roll_limit <= MAX_ROLL_COINS else self.rolls_left
        for counted in range(first, self.rolls_left + 1):
            self.display.show_rolls(counted)
            self._play("count")
            self._wait_and_poll(self.roll_count_step_ms)
        self._wait_and_poll(self.roll_count_hold_ms)

    def _end_session(self) -> None:
        if not self.play_end:
            return
        self.state = "ending"
        self._play("end")
        self._animate(self.display.show_end, self.end_ms)

    def _animate(self, show, duration_ms: int) -> None:
        """Call show(progress) at up to 60 fps, with progress running from 0 to 1."""
        if duration_ms <= 0:
            show(1.0)
            return
        # Draw the first frame before the clock starts so setup causes no jump.
        show(0.0)
        start = next_frame = time.perf_counter()
        while True:
            if self._stopping():
                return
            if self.on_wait is not None:
                self.on_wait()
            self._poll_locked_presses()
            next_frame = max(next_frame + 1.0 / 60.0, time.perf_counter())
            time.sleep(max(0.001, next_frame - time.perf_counter()))
            elapsed_ms = (time.perf_counter() - start) * 1000.0
            if elapsed_ms >= duration_ms:
                break
            show(elapsed_ms / duration_ms)
        show(1.0)

    def _busy_press(self) -> None:
        if self.state != "counting" and not self._sounding():  # Nothing may sound over another cue.
            self._play("busy")
        self._log(
            "locked_press",
            locked_press=True,
            grid=self.grid,
            winning_lines=self.last_winning_lines,
            foods_dispensed=self.last_foods_dispensed,
        )

    def _stopped_press(self) -> None:
        self.state = "stopped"
        if self._out_of_rolls_only():
            self.display.show_end(1.0)
        else:
            self.display.show_out_of_food(True)
        self._play("out_of_food")
        self._log(
            "stopped_press",
            stopped_press=True,
            grid=self.grid,
            winning_lines=[],
            foods_dispensed=[],
        )

    def _run_pay(self) -> None:
        """A press drops pay_food at once, with no spin."""
        self.rounds_played += 1
        self.rolls_left -= 1
        self.display.set_rolls(self.rolls_left, self.roll_limit)
        self.last_winning_lines = []
        self.last_foods_dispensed = []
        food = self.pay_food
        remaining = self.stock.remaining().get(food, 0)
        if remaining <= 0:
            self.display.show_out_of_food(True)
            self._play("out_of_food")
            self._log("stopped_press", stopped_press=True, winning_lines=[], foods_dispensed=[])
        else:
            success = True
            if self.servo is not None:
                success = bool(self.servo.dispense(food))
            if success:
                self._begin_drop()
                try:
                    if hasattr(self.display, "show_pay"):
                        pay_ms = 700 if self.spin_ms > 0 or self.result_pause_ms else 0
                        self._animate(lambda progress: self.display.show_pay(food, progress), pay_ms)
                    self._play("drop")
                    self.stock.apply_dispense(food)
                    self.last_foods_dispensed.append(food)
                    self._log("dispense", foods_dispensed=list(self.last_foods_dispensed))
                finally:
                    self._end_drop()
            self._log("round_win", foods_dispensed=list(self.last_foods_dispensed))
        self._wait_for_sound()
        if self.is_stopped():
            self._end_session()
        else:
            self._count_rolls()
        self._wait_for_sound()
        self._show_resting()

    def _run_round(self) -> None:
        self.rounds_played += 1
        self.rolls_left -= 1
        self.display.set_rolls(self.rolls_left, self.roll_limit)
        self.last_winning_lines = []
        self.last_foods_dispensed = []
        stock = self.stock.remaining()
        forced, self._forced_grid = self._forced_grid, None
        rules = self._win_rules()
        if forced is not None and is_payable(forced, stock, **rules):
            self.grid = forced
        else:
            self.grid = generate_grid(
                self.win_rate,
                rng=self.rng,
                foods=self.stock.foods,
                stock=stock,
                **rules,
            )
        self.state = "spinning"
        self._spin_columns()
        if self._stopping():
            return

        wins = detect_wins(self.grid, **rules)
        self.last_winning_lines = wins
        if wins:
            self._handle_win(wins)
        else:
            self._handle_lose()
        if self._stopping():
            return
        self._hold_result()
        self._wait_for_sound()
        if self._stopping():
            return
        if self.is_stopped():
            self._end_session()
        else:
            self._count_rolls()
        self._wait_for_sound()
        if self._stopping():
            return
        self._show_resting()

    def _spin_columns(self) -> None:
        spinning = [True, True, True]
        gap_ms = max(0, self.column_stop_gap_ms)
        # The display and ticks need every stop time up front so each reel can
        # slow down and land exactly when its stop sound plays.
        stop_times_ms = [self.spin_ms + col * gap_ms for col in range(3)]
        ticks = spin_tick_times(stop_times_ms)
        if self._sound_on("spin"):
            self.audio.play_ticks(ticks)
            if self.lock_during_sound and ticks:
                self._sound_until = max(self._sound_until, time.monotonic() + max(ticks))
        self.display.show_spin(
            {
                "grid": self.grid,
                "spinning_columns": list(spinning),
                "settled": False,
                "stop_times_ms": stop_times_ms,
                "foods": reel_symbols(self.stock.available()),
            }
        )
        self._wait_and_poll(self.spin_ms)
        for col in range(3):
            spinning[col] = False
            if col == 2:
                self.audio.stop("spin")
            self._play("column_stop")
            self.display.show_spin(
                {
                    "grid": self.grid,
                    "spinning_columns": list(spinning),
                    "settled": col == 2,
                }
            )
            settle_ms = gap_ms if col < 2 else self.result_pause_ms
            if settle_ms:
                self._wait_and_poll(settle_ms)
            else:
                self._poll_locked_presses()

    def _handle_win(self, wins: list[dict]) -> None:
        self.state = "win"
        self.display.show_win(self.grid, wins)
        for _line in wins:
            self._play("win")
            self._wait_and_poll(self.win_highlight_ms // len(wins))
        self.display.show_win_popup(self.grid, wins)
        for line in wins:
            food = line["food"]
            success = True
            if self.servo is not None:
                success = bool(self.servo.dispense(food))
            if success:
                self._begin_drop()
                try:
                    self._play("drop")
                    self.stock.apply_dispense(food)
                    self.last_foods_dispensed.append(food)
                    self._log(
                        "dispense",
                        grid=self.grid,
                        winning_lines=wins,
                        foods_dispensed=list(self.last_foods_dispensed),
                    )
                finally:
                    self._end_drop()
            # Several foods drop one at a time, so each one is seen and heard.
            self._wait_and_poll(self.drop_gap_ms if line is not wins[-1] else 0)
        self._log(
            "round_win",
            grid=self.grid,
            winning_lines=wins,
            foods_dispensed=list(self.last_foods_dispensed),
        )

    def _handle_lose(self) -> None:
        self.state = "lose"
        self.display.show_lose(self.grid)
        self._play("lose")
        self._poll_locked_presses()
        self._log(
            "round_lose",
            grid=self.grid,
            winning_lines=[],
            foods_dispensed=[],
        )

    def _hold_result(self) -> None:
        hold_ms = self.win_popup_ms if self.state == "win" else self.result_hold_ms
        if hold_ms > 0:
            self._wait_and_poll(hold_ms)

    def _wait_and_poll(self, duration_ms: int) -> None:
        deadline = time.monotonic() + max(0, duration_ms) / 1000.0
        while True:
            if self._stopping():
                return
            if self.on_wait is not None:
                self.on_wait()
            tick = getattr(self.display, "tick_spin", None)
            if callable(tick):
                tick()
            self._poll_locked_presses()
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            time.sleep(min(0.01, remaining))
        self._poll_locked_presses()

    def _stopping(self) -> bool:
        check = self.should_stop
        return bool(check()) if callable(check) else False

    def _poll_locked_presses(self) -> None:
        if self.button is None:
            return
        while self.button.poll_press():
            if self.state not in ("idle", "stopped"):
                self._busy_press()
            elif self.is_stopped():
                self._stopped_press()

    def _log(self, event_type: str, **fields) -> None:
        extra = {"rolls_left": self.rolls_left}
        if "extra_food" in fields:
            extra["food"] = fields["extra_food"]
        if "empty" in fields:
            extra["empty"] = bool(fields["empty"])
        payload = {
            "grid": fields.get("grid", self.grid),
            "winning_lines": fields.get("winning_lines", self.last_winning_lines),
            "foods_dispensed": fields.get(
                "foods_dispensed", self.last_foods_dispensed
            ),
            "remaining_stock": self.stock.remaining(),
            "total_rewards": self.stock.total_rewards,
            "locked_press": fields.get("locked_press", False),
            "stopped_press": fields.get("stopped_press", False),
            "extra": extra,
        }
        self.log.write(event_type, **payload)
