"""Mock button and servo for Windows bench tests."""

from __future__ import annotations

import time
from collections import deque
from typing import Deque, List, Optional


class MockButton:
    """Scripted button with debounce. Keyboard polling can be added later."""

    def __init__(self, debounce_ms: int = 50, scripted_presses: Optional[int] = None):
        self.debounce_ms = int(debounce_ms)
        self._queue: Deque[float] = deque()
        self._last_accepted = 0.0
        self.press_count = 0
        if scripted_presses:
            for _ in range(int(scripted_presses)):
                self.queue_press()

    def queue_press(self) -> None:
        self._queue.append(time.monotonic())

    def poll_press(self) -> bool:
        if not self._queue:
            return False
        now = time.monotonic()
        self._queue.popleft()
        if self.debounce_ms > 0 and self._last_accepted:
            elapsed_ms = (now - self._last_accepted) * 1000.0
            if elapsed_ms < self.debounce_ms:
                return False
        self._last_accepted = now
        self.press_count += 1
        return True

    def close(self) -> None:
        self._queue.clear()


class MockServo:
    """Records dispenses. Returns True unless fail_next is set."""

    def __init__(self):
        self.dispenses: List[str] = []
        self.nudges = 0
        self.fail_next = False

    def dispense(self, food: str) -> bool:
        if self.fail_next:
            self.fail_next = False
            return False
        self.dispenses.append(food)
        return True

    def nudge(self) -> bool:
        self.nudges += 1
        return True

    def close(self) -> None:
        return None
