"""Read and filter the JSONL event log. Live view stays independent of the slot game."""

from __future__ import annotations

import json
import threading
from datetime import datetime, timezone
from pathlib import Path

from config import REPO_ROOT

PARTS = ("display", "speaker", "button", "camera", "mic", "servo", "pi")
PART_ALIASES = {
    "audio": "speaker",
    "speaker": "speaker",
    "display": "display",
    "button": "button",
    "camera": "camera",
    "mic": "mic",
    "microphone": "mic",
    "servo": "servo",
    "pi": "pi",
    "raspberry": "pi",
    "raspberry pi": "pi",
}

_WRITE_LOCK = threading.Lock()


def default_log_path() -> Path:
    return REPO_ROOT / "logs" / "events.jsonl"


def resolve_log_path(path=None) -> Path:
    if path is None or str(path).strip() == "":
        return default_log_path()
    raw = Path(str(path))
    if raw.is_absolute():
        return raw
    return REPO_ROOT / raw


def normalize_part(name) -> str:
    key = str(name or "").strip().lower()
    return PART_ALIASES.get(key, key)


def related_parts(event: dict) -> set[str]:
    """Parts this event belongs to, including inferred game events."""
    found: set[str] = set()
    if not isinstance(event, dict):
        return found
    for key in ("part", "device"):
        part = normalize_part(event.get(key))
        if part in PARTS:
            found.add(part)
    for extra_key in ("extra", "extras"):
        extra = event.get(extra_key)
        if isinstance(extra, dict):
            part = normalize_part(extra.get("part") or extra.get("device"))
            if part in PARTS:
                found.add(part)
    event_type = str(event.get("event_type") or "").lower()
    for name in PARTS:
        if name in event_type:
            found.add(name)
    if "audio" in event_type:
        found.add("speaker")
    foods = event.get("foods_dispensed")
    if event_type == "dispense" or (isinstance(foods, list) and foods):
        found.add("servo")
    if event_type in {"locked_press", "stopped_press"} or event.get("locked_press") or event.get(
        "stopped_press"
    ):
        found.add("button")
    return found


def event_matches_part(event: dict, part: str) -> bool:
    wanted = normalize_part(part)
    if not wanted:
        return True
    return wanted in related_parts(event)


def read_events(path=None) -> list[dict]:
    log_path = resolve_log_path(path)
    if not log_path.is_file():
        return []
    events = []
    try:
        lines = log_path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return []
    for line in lines:
        text = line.strip()
        if not text:
            continue
        try:
            item = json.loads(text)
        except json.JSONDecodeError:
            continue
        if isinstance(item, dict):
            events.append(item)
    return events


def query_events(path=None, part=None, limit=None) -> list[dict]:
    events = read_events(path)
    if part:
        events = [item for item in events if event_matches_part(item, part)]
    events = list(reversed(events))
    if limit is not None:
        events = events[: max(0, int(limit))]
    return events


def append_event(path, event: dict) -> dict:
    log_path = resolve_log_path(path)
    log_path.parent.mkdir(parents=True, exist_ok=True)
    payload = dict(event)
    payload.setdefault("timestamp", datetime.now(timezone.utc).isoformat())
    line = json.dumps(payload) + "\n"
    with _WRITE_LOCK:
        with log_path.open("a", encoding="utf-8") as handle:
            handle.write(line)
    return payload


def write_health_events(path, parts: list[dict]) -> list[dict]:
    """Record one health_check event per part so the Logs tab can filter them."""
    written = []
    for item in parts:
        name = normalize_part(item.get("name"))
        ok = bool(item.get("ok"))
        detail = str(item.get("detail") or "")
        event = {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "event_type": "health_check",
            "part": name,
            "ok": ok,
            "detail": detail,
            "grid": None,
            "winning_lines": [],
            "foods_dispensed": [],
            "remaining_stock": {},
            "total_rewards": 0,
            "locked_press": False,
            "stopped_press": False,
        }
        written.append(append_event(path, event))
        mark = "ok" if ok else "FAIL"
        print(f"health {name}: {mark} {detail}".rstrip(), flush=True)
    return written
