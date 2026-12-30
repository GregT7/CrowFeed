"""How each reel moves during a spin, and when it ticks. No drawing happens here."""

from __future__ import annotations

import random
from typing import Sequence

from slot_game.slot import FOODS


class ReelMotion:
    """One reel's whole spin, planned up front as a function of time.

    The strip runs from the result (top) through random foods to the symbols
    already on screen (bottom). Rolling it down by exactly `travel` cells carries
    the old symbols out of view and lands the result.
    """

    CRUISE = 2.5  # cells per second, nudged per reel so it lands on a whole cell
    RAMP_UP = 1.5  # seconds
    RAMP_DOWN = 3.5  # seconds, at one constant deceleration down to a standstill

    def __init__(
        self,
        start: Sequence[str],
        result: Sequence[str],
        duration: float,
        rng=random,
        foods: Sequence[str] = FOODS,
    ):
        self.duration = max(0.0, float(duration))
        self.up = min(self.RAMP_UP, 0.25 * self.duration)
        self.down = min(self.RAMP_DOWN, 0.5 * self.duration)
        # Seconds at full speed that would cover the same distance as the ramps.
        effective = self.duration - (self.up + self.down) / 2.0
        # At least 3 cells, so every symbol on screen is replaced.
        self.travel = max(3, round(self.CRUISE * effective))
        self.speed = self.travel / effective if effective else 0.0
        self.symbols = list(result)
        while len(self.symbols) < self.travel:
            choices = [f for f in foods if f != self.symbols[-1]] or list(foods) or ["blank"]
            self.symbols.append(rng.choice(choices))
        self.symbols.extend(start)

    @staticmethod
    def _ramp(s: float) -> float:
        # Integral of smoothstep: speed eases in without a jerk.
        return s**3 - s**4 / 2.0

    def position(self, elapsed: float) -> float:
        """Cells rolled so far, from 0 to travel."""
        if elapsed >= self.duration:
            return float(self.travel)
        if elapsed <= 0.0:
            return 0.0
        if elapsed < self.up:
            return self.speed * self.up * self._ramp(elapsed / self.up)
        left = self.duration - elapsed
        if left < self.down:
            return self.travel - self.speed * left**2 / (2.0 * self.down)
        return self.speed * (elapsed - self.up / 2.0)


def spin_tick_times(stop_times_ms: Sequence[float]) -> list[float]:
    """Seconds at which a food rolls into place on the last reel to stop.

    One reel keeps the ticks sparse, and the last one turns for the whole spin,
    so the ticks speed up, run and slow down as one. Its landing is left to the
    column_stop cue.
    """
    reel = ReelMotion([], FOODS[:3], max(stop_times_ms) / 1000.0)
    ticks = []
    for cell in range(1, reel.travel):
        low, high = 0.0, reel.duration
        for _ in range(24):
            middle = (low + high) / 2.0
            if reel.position(middle) < cell:
                low = middle
            else:
                high = middle
        ticks.append(high)
    return ticks
