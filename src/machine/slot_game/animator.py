"""Rolls the reels smoothly on screen while a round is spinning."""

from __future__ import annotations

import threading
import time

from slot_game.reels import ReelMotion
from slot_game.renderer import as_grid, parse_spin_frame
from slot_game.slot import FOODS, reel_symbols


class SpinAnimator:
    """Roll the reels at 60 fps between the round's sparse show_spin() calls."""

    FRAME_S = 1.0 / 60.0
    DEFAULT_STOP_TIMES_MS = (7000, 9000, 11000)

    def __init__(self, display):
        self.display = display
        self._thread = None
        self._stop = threading.Event()
        self._lock = threading.Lock()
        self._grid = None
        self._reels: list[ReelMotion] = []
        self._landed = [False, False, False]
        self._drawn = None
        self._t0 = 0.0

    def start(self, frame_state) -> None:
        parsed = parse_spin_frame(frame_state)
        landed = [not spinning for spinning in parsed["spinning"]]
        if self._thread is not None and self._thread.is_alive():
            with self._lock:
                self._landed = landed
            return
        state = frame_state if isinstance(frame_state, dict) else {}
        stops = state.get("stop_times_ms") or self.DEFAULT_STOP_TIMES_MS
        foods = reel_symbols(state.get("foods") or FOODS)
        grid = parsed["grid"]
        before = as_grid(self.display.renderer.last_grid)
        with self._lock:
            self._grid = grid
            self._landed = landed
            self._reels = [
                ReelMotion(
                    [before[row][col] for row in range(3)],
                    [grid[row][col] for row in range(3)],
                    stops[col] / 1000.0,
                    foods=foods,
                )
                for col in range(3)
            ]
            self._drawn = None
            self._t0 = time.perf_counter()
        self._stop.clear()
        self._draw(0.0)
        self._thread = threading.Thread(target=self._run, name="crowfeed-spin", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop.set()
        thread = self._thread
        if thread is not None and thread.is_alive() and threading.current_thread() is not thread:
            thread.join(timeout=0.8)
        self._thread = None

    def frame_at(self, elapsed: float) -> dict:
        with self._lock:
            reels = []
            offsets = []
            spinning = []
            for reel, landed in zip(self._reels, self._landed):
                pos = float(reel.travel) if landed else reel.position(elapsed)
                reels.append((reel.symbols, pos - reel.travel))
                offsets.append(pos % 1.0)
                spinning.append(pos < reel.travel)
            return {"grid": self._grid, "offsets": offsets, "spinning": spinning, "reels": reels}

    def _draw(self, elapsed: float) -> None:
        frame = self.frame_at(elapsed)
        shown = [top for _symbols, top in frame["reels"]]
        if shown == self._drawn:
            return
        self._drawn = shown
        with self.display._draw_lock:
            if self._stop.is_set() or self.display._closed:
                return
            self.display.renderer.render_spin(frame)
            self.display.renderer.draw_network()
            self.display._present()

    def _run(self) -> None:
        # time.sleep is far more precise than Event.wait on Windows, where the
        # latter rounds each frame up and drops the reels to about 40 fps.
        next_frame = time.perf_counter() + self.FRAME_S
        while not self._stop.is_set() and not self.display._closed:
            time.sleep(max(0.001, next_frame - time.perf_counter()))
            now = time.perf_counter()
            next_frame = max(next_frame + self.FRAME_S, now)
            self._draw(now - self._t0)
