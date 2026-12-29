"""JSONL event log for CrowFeed rounds and locked button presses."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Optional


class EventLog:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)

    def write(
        self,
        event_type: str,
        *,
        grid: Any = None,
        winning_lines: Any = None,
        foods_dispensed: Any = None,
        remaining_stock: Any = None,
        total_rewards: Any = None,
        locked_press: bool = False,
        stopped_press: bool = False,
        extra: Optional[dict] = None,
    ) -> dict:
        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "event_type": event_type,
            "grid": grid,
            "winning_lines": winning_lines if winning_lines is not None else [],
            "foods_dispensed": foods_dispensed if foods_dispensed is not None else [],
            "remaining_stock": remaining_stock if remaining_stock is not None else {},
            "total_rewards": total_rewards if total_rewards is not None else 0,
            "locked_press": bool(locked_press),
            "stopped_press": bool(stopped_press),
        }
        if extra:
            event.update(extra)
        with self.path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(event) + "\n")
        return event

    def close(self) -> None:
        return None
