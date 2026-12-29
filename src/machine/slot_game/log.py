"""JSONL event log for CrowFeed rounds and locked button presses."""

from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Optional

# Fields that belong on the event itself. Anything else is stored as extras.
_CORE_FIELDS = {
    "timestamp",
    "event_type",
    "grid",
    "winning_lines",
    "foods_dispensed",
    "remaining_stock",
    "total_rewards",
    "locked_press",
    "stopped_press",
    "extra",
    "extras",
}


class EventLog:
    def __init__(self, path: str | Path, store=None):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.store = store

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
        extras = dict(extra) if extra else {}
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
        if extras:
            event.update(extras)
        with self.path.open("a", encoding="utf-8") as handle:
            handle.write(json.dumps(event) + "\n")
        if self.store is not None:
            stored = dict(event)
            stored["extras"] = extras
            # Keep flattened JSONL keys, and also the extras object for SQLite.
            leftover = {key: value for key, value in event.items() if key not in _CORE_FIELDS}
            if leftover:
                stored["extras"] = {**extras, **leftover}
            self.store.insert_event(stored)
        return event

    def close(self) -> None:
        return None
