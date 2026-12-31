"""SQLite file for settings, session events and periodic machine stats."""

from __future__ import annotations

import bisect
import json
import re
import sqlite3
import threading
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Optional

SCHEMA = """
CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    timestamp TEXT NOT NULL,
    event_type TEXT NOT NULL,
    grid TEXT,
    winning_lines TEXT,
    foods_dispensed TEXT,
    remaining_stock TEXT,
    total_rewards INTEGER,
    locked_press INTEGER NOT NULL DEFAULT 0,
    stopped_press INTEGER NOT NULL DEFAULT 0,
    extras TEXT
);
CREATE INDEX IF NOT EXISTS idx_events_timestamp ON events(timestamp);
CREATE INDEX IF NOT EXISTS idx_events_type ON events(event_type);
CREATE TABLE IF NOT EXISTS stats (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    timestamp TEXT NOT NULL,
    temperature_c REAL,
    free_memory_bytes INTEGER
);
CREATE INDEX IF NOT EXISTS idx_stats_timestamp ON stats(timestamp);
CREATE TABLE IF NOT EXISTS settings (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
"""

DEFAULT_LIMIT = 100
MAX_LIMIT = 1000

# An unencoded "+" in a query string arrives as a space.
_SPACED_OFFSET = re.compile(r"(T\d{2}:\d{2}(?::\d{2}(?:[.,]\d+)?)?) (\d{2}:?\d{2})$", re.IGNORECASE)


def normalize_timestamp(value: str) -> str:
    """Convert an ISO timestamp to the UTC isoformat stored in events."""
    raw = str(value).strip()
    text = _SPACED_OFFSET.sub(r"\1+\2", raw)
    if text[-1:] in ("Z", "z"):
        text = text[:-1] + "+00:00"
    try:
        parsed = datetime.fromisoformat(text)
        if parsed.tzinfo is None:
            parsed = parsed.replace(tzinfo=timezone.utc)
        return parsed.astimezone(timezone.utc).isoformat()
    except (ValueError, OverflowError):
        return raw


def _text(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    return str(value)


def _title_case(value: Any) -> str:
    return " ".join(word[0].upper() + word[1:] for word in re.split(r"[_\s]+", _text(value)) if word)


def visible_text(event: dict) -> tuple[str, str, str]:
    """The Event, Part, and Details cells, built like LogEvent in the phone app."""
    extras = event.get("extras") if isinstance(event.get("extras"), dict) else {}

    def field(name: str) -> Any:
        value = event.get(name)
        return extras.get(name) if value is None else value

    kind = _text(event.get("event_type"))
    foods = event.get("foods_dispensed")
    foods = foods if isinstance(foods, list) else []
    part = _text(field("part"))
    if not part:
        if kind == "dispense" or foods:
            part = "servo"
        elif kind in ("locked_press", "stopped_press"):
            part = "button"
    bits = []
    ok = field("ok")
    if isinstance(ok, bool):
        bits.append("OK" if ok else "Failed")
    detail = _text(field("detail"))
    if detail:
        bits.append(detail)
    if foods:
        bits.append(", ".join(_title_case(food) for food in foods))
    rolls = field("rolls_left")
    if rolls is not None:
        bits.append(f"{_text(rolls)} Rolls Left")
    return _title_case(kind), _title_case(part), ", ".join(bits)


def _matches_text(event: dict, needle: str) -> bool:
    return any(needle in cell.lower() for cell in visible_text(event))


def _dumps(value: Any) -> str:
    return json.dumps(value, separators=(",", ":"))


def _loads(raw: Optional[str], default: Any) -> Any:
    if raw is None or raw == "":
        return default
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return default


class Store:
    """Owns data/crowfeed.sqlite. EventLog and Flask share one instance."""

    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self._lock = threading.Lock()
        self._conn = sqlite3.connect(str(self.path), check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        with self._lock:
            self._conn.execute("PRAGMA journal_mode=WAL")
            self._conn.executescript(SCHEMA)
            columns = {row["name"] for row in self._conn.execute("PRAGMA table_info(stats)")}
            for column in ("wifi", "ip"):
                if column not in columns:
                    self._conn.execute(f"ALTER TABLE stats ADD COLUMN {column} TEXT")
            self._conn.commit()

    def close(self) -> None:
        with self._lock:
            try:
                self._conn.close()
            except sqlite3.Error:
                pass

    def read_settings(self) -> dict:
        """Every saved setting. Values are stored as JSON."""
        with self._lock:
            rows = self._conn.execute("SELECT key, value FROM settings ORDER BY rowid").fetchall()
        # Text typed straight into the table without JSON quotes is kept as is.
        return {row["key"]: _loads(row["value"], row["value"]) for row in rows}

    def write_settings(self, settings: dict) -> None:
        """Save these settings together, leaving any others alone."""
        rows = [(str(key), _dumps(value)) for key, value in settings.items()]
        with self._lock, self._conn:
            self._conn.executemany(
                "INSERT INTO settings (key, value) VALUES (?, ?) "
                "ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                rows,
            )

    def insert_event(self, event: dict) -> None:
        extras = event.get("extras")
        if extras is None:
            extras = event.get("extra") or {}
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO events (
                    timestamp, event_type, grid, winning_lines, foods_dispensed,
                    remaining_stock, total_rewards, locked_press, stopped_press, extras
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    event.get("timestamp"),
                    event.get("event_type"),
                    _dumps(event.get("grid")),
                    _dumps(event.get("winning_lines") if event.get("winning_lines") is not None else []),
                    _dumps(event.get("foods_dispensed") if event.get("foods_dispensed") is not None else []),
                    _dumps(event.get("remaining_stock") if event.get("remaining_stock") is not None else {}),
                    int(event.get("total_rewards") or 0),
                    1 if event.get("locked_press") else 0,
                    1 if event.get("stopped_press") else 0,
                    _dumps(extras if extras is not None else {}),
                ),
            )
            self._conn.commit()

    def insert_stats(
        self,
        *,
        timestamp: str,
        temperature_c: Optional[float],
        free_memory_bytes: Optional[int],
        wifi: Optional[str] = None,
        ip: Optional[str] = None,
    ) -> None:
        with self._lock:
            self._conn.execute(
                """
                INSERT INTO stats (timestamp, temperature_c, free_memory_bytes, wifi, ip)
                VALUES (?, ?, ?, ?, ?)
                """,
                (timestamp, temperature_c, free_memory_bytes, wifi, ip),
            )
            self._conn.commit()

    def query_events(
        self,
        *,
        event_type: Optional[str] = None,
        text: Optional[str] = None,
        since: Optional[str] = None,
        limit: Optional[int] = None,
        part: Optional[str] = None,
        until: Optional[str] = None,
    ) -> list[dict]:
        clauses = []
        params: list[Any] = []
        if event_type:
            clauses.append("event_type = ?")
            params.append(event_type)
        if since:
            clauses.append("timestamp >= ?")
            params.append(normalize_timestamp(since))
        if until:
            clauses.append("timestamp <= ?")
            params.append(normalize_timestamp(until))
        where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        cap = DEFAULT_LIMIT if limit is None else int(limit)
        cap = max(1, min(MAX_LIMIT, cap))
        sql = f"SELECT * FROM events {where} ORDER BY id DESC"
        with self._lock:
            rows = self._conn.execute(sql, params).fetchall()
        events = [self._event_from_row(row) for row in rows]
        needle = (text or "").strip().lower()
        if needle:
            events = [event for event in events if _matches_text(event, needle)]
        wanted = (part or "").strip()
        if wanted:
            from live_view.logs import event_matches_part

            events = [event for event in events if event_matches_part(event, wanted)]
        events = events[:cap]
        if events:
            with self._lock:
                starts = [
                    row[0]
                    for row in self._conn.execute(
                        "SELECT id FROM events WHERE event_type = 'session_start' ORDER BY id"
                    )
                ]
            # Derived on read, so events logged before this existed get one too.
            for event in events:
                event["session_number"] = bisect.bisect_right(starts, event["id"]) or None
        return events

    def latest_stats(self) -> Optional[dict]:
        with self._lock:
            row = self._conn.execute(
                "SELECT timestamp, temperature_c, free_memory_bytes, wifi, ip FROM stats ORDER BY id DESC LIMIT 1"
            ).fetchone()
        if row is None:
            return None
        return dict(row)

    def _event_from_row(self, row: sqlite3.Row) -> dict:
        extras = _loads(row["extras"], {})
        if not isinstance(extras, dict):
            extras = {"value": extras}
        event = {
            "id": row["id"],
            "timestamp": row["timestamp"],
            "event_type": row["event_type"],
            "grid": _loads(row["grid"], None),
            "winning_lines": _loads(row["winning_lines"], []),
            "foods_dispensed": _loads(row["foods_dispensed"], []),
            "remaining_stock": _loads(row["remaining_stock"], {}),
            "total_rewards": row["total_rewards"],
            "locked_press": bool(row["locked_press"]),
            "stopped_press": bool(row["stopped_press"]),
            "extras": extras,
        }
        for key, value in extras.items():
            event.setdefault(key, value)
        return event
