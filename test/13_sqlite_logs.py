"""US-L11/US-L12: SQLite events, JSONL still written, /logs filters and stats."""

from __future__ import annotations

import json
import socket
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from mocks.camera import MockCamera  # noqa: E402
from mocks.mic import MockMic  # noqa: E402
from live_view.server import create_app, shutdown_app  # noqa: E402
from slot_game.log import EventLog  # noqa: E402
from store.sqlite_store import Store  # noqa: E402
from store.stats import WINDOWS_FREE_MEMORY_BYTES, WINDOWS_TEMPERATURE_C, StatsSampler, read_stats  # noqa: E402


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_get(url: str, timeout: float = 5.0):
    request = urllib.request.Request(url, method="GET")
    return urllib.request.urlopen(request, timeout=timeout)


def wait_until_up(base: str, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    while time.time() < deadline:
        try:
            with http_get(base + "/health", timeout=0.5) as response:
                if response.status == 200:
                    return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"server did not start: {last_error}")


def read_json(url: str) -> dict:
    with http_get(url) as response:
        return json.loads(response.read().decode("utf-8"))


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    sample = read_stats(mock=True)
    check("mock temperature", sample["temperature_c"] == WINDOWS_TEMPERATURE_C, str(sample))
    check("mock memory", sample["free_memory_bytes"] == WINDOWS_FREE_MEMORY_BYTES, str(sample))

    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        db_path = tmp_path / "data" / "crowfeed.sqlite"
        jsonl_path = tmp_path / "logs" / "events.jsonl"
        store = Store(db_path)
        log = EventLog(jsonl_path, store=store)
        first = log.write(
            "round_win",
            grid=[["peanuts", "peanuts", "peanuts"]],
            winning_lines=[{"kind": "row", "index": 0, "food": "peanuts"}],
            foods_dispensed=["peanuts"],
            remaining_stock={"peanuts": 9},
            total_rewards=1,
            extra={"rolls_left": 9},
        )
        log.write(
            "round_lose",
            grid=[["grapes", "peanuts", "mealworms"]],
            extra={"rolls_left": 8},
        )
        log.write("locked_press", locked_press=True, extra={"rolls_left": 8})
        check("sqlite file exists", db_path.is_file(), str(db_path))
        check("jsonl still written", jsonl_path.is_file(), str(jsonl_path))
        jsonl_events = [
            json.loads(line)
            for line in jsonl_path.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        check("jsonl has three events", len(jsonl_events) == 3, str(len(jsonl_events)))
        stored = store.query_events(limit=10)
        check("sqlite has three events", len(stored) == 3, str(len(stored)))
        win = next(event for event in stored if event["event_type"] == "round_win")
        for field in (
            "timestamp",
            "event_type",
            "grid",
            "winning_lines",
            "foods_dispensed",
            "remaining_stock",
            "total_rewards",
            "locked_press",
            "stopped_press",
            "extras",
        ):
            check(f"sqlite field {field}", field in win, str(win.keys()))
        check("sqlite extras rolls_left", win["extras"].get("rolls_left") == 9, str(win["extras"]))
        check("sqlite win food", win["foods_dispensed"] == ["peanuts"], str(win["foods_dispensed"]))
        typed = store.query_events(event_type="round_lose")
        check("filter event_type", len(typed) == 1 and typed[0]["event_type"] == "round_lose", str(typed))
        text_hits = store.query_events(text="peanuts")
        check("filter text", any(event["event_type"] == "round_win" for event in text_hits), str(text_hits))
        limited = store.query_events(limit=1)
        check("filter limit", len(limited) == 1, str(len(limited)))
        later = store.query_events(since=first["timestamp"])
        check("filter since includes first", any(event["timestamp"] == first["timestamp"] for event in later), str(later))

        readable = store.query_events(text="Round Win")
        check("filter readable name", [event["event_type"] for event in readable] == ["round_win"], str(readable))
        raw_name = store.query_events(text="round_w")
        check("filter raw name", [event["event_type"] for event in raw_name] == ["round_win"], str(raw_name))

        ranged = Store(tmp_path / "range.sqlite")
        try:
            for hour, kind in ((10, "a"), (11, "b"), (12, "c")):
                ranged.insert_event({"timestamp": f"2026-12-29T{hour}:00:00.123456+00:00", "event_type": kind})
            hits = ranged.query_events(since="2026-12-29T11:00:00.123456Z", until="2026-12-29T11:00:00.123456Z")
            check("range with Z", [event["event_type"] for event in hits] == ["b"], str(hits))
            hits = ranged.query_events(since="2026-12-29T05:00:00-06:00", until="2026-12-29T13:30:00+02:00")
            check("range with offsets", [event["event_type"] for event in hits] == ["b"], str(hits))
            hits = ranged.query_events(until="2026-12-29T10:30:00Z")
            check("filter until", [event["event_type"] for event in hits] == ["a"], str(hits))
            check("no session before the first", hits and hits[0]["session_number"] is None, str(hits))
            for hour, kind in ((13, "session_start"), (14, "d"), (15, "session_start"), (16, "d")):
                ranged.insert_event({"timestamp": f"2026-12-29T{hour}:00:00+00:00", "event_type": kind})
            hits = ranged.query_events(event_type="d")
            check("derived session numbers", [event["session_number"] for event in hits] == [2, 1], str(hits))
        finally:
            ranged.close()

        sampler = StatsSampler(store, interval_s=30, mock=True)
        sampler.sample_once()
        latest = store.latest_stats()
        check("stats stored", latest is not None, str(latest))
        if latest:
            check("stats temperature", latest["temperature_c"] == WINDOWS_TEMPERATURE_C, str(latest))
            check("stats memory", latest["free_memory_bytes"] == WINDOWS_FREE_MEMORY_BYTES, str(latest))

        from live_view.server import make_live_server

        port = free_port()
        camera = MockCamera(width=160, height=120, fps=10)
        mic = MockMic(sample_rate=16000, chunk_ms=40)
        app = create_app(camera=camera, mic=mic, store=store)
        server = make_live_server("127.0.0.1", port, app)
        thread = threading.Thread(target=server.serve_forever, name="logs-flask-test", daemon=True)
        thread.start()
        base = f"http://127.0.0.1:{port}"
        try:
            wait_until_up(base)
            with http_get(base + "/") as response:
                check("GET / still works", response.status == 200, str(response.status))
            with http_get(base + "/health") as response:
                payload = json.loads(response.read().decode("utf-8"))
                check("GET /health still works", payload.get("ok") is True, str(payload))
            with http_get(base + "/sync") as response:
                payload = json.loads(response.read().decode("utf-8"))
                check("GET /sync still works", payload.get("ok") is True, str(payload))

            all_logs = read_json(base + "/logs")
            check("GET /logs ok", all_logs.get("ok") is True, str(all_logs))
            check("GET /logs events", len(all_logs.get("events") or []) == 3, str(all_logs))
            wins = read_json(base + "/logs?event_type=round_win")
            check(
                "GET /logs event_type",
                [event["event_type"] for event in wins.get("events") or []] == ["round_win"],
                str(wins),
            )
            peanuts = read_json(base + "/logs?text=peanuts")
            check(
                "GET /logs text",
                any(event["event_type"] == "round_win" for event in peanuts.get("events") or []),
                str(peanuts),
            )
            one = read_json(base + "/logs?limit=1")
            check("GET /logs limit", len(one.get("events") or []) == 1, str(one))
            since = read_json(base + "/logs?since=" + first["timestamp"])
            check("GET /logs since", len(since.get("events") or []) >= 1, str(since))
            start = datetime.fromisoformat(first["timestamp"])
            before = (start - timedelta(seconds=1)).astimezone(timezone(timedelta(hours=-6)))
            after = (start + timedelta(hours=1)).astimezone(timezone.utc)
            empty = read_json(base + "/logs?" + urllib.parse.urlencode({"until": before.isoformat()}))
            check("GET /logs until excludes later", empty.get("events") == [], str(empty))
            window = read_json(
                base
                + "/logs?"
                + urllib.parse.urlencode(
                    {"since": before.isoformat(), "until": after.isoformat().replace("+00:00", "Z")}
                )
            )
            check("GET /logs range", len(window.get("events") or []) == 3, str(window))
            named = read_json(base + "/logs?text=round%20win")
            check(
                "GET /logs readable name",
                [event["event_type"] for event in named.get("events") or []] == ["round_win"],
                str(named),
            )
            stats = read_json(base + "/logs/stats")
            check("GET /logs/stats ok", stats.get("ok") is True, str(stats))
            check("GET /logs/stats temperature", stats.get("temperature_c") == WINDOWS_TEMPERATURE_C, str(stats))
            check("GET /logs/stats memory", stats.get("free_memory_bytes") == WINDOWS_FREE_MEMORY_BYTES, str(stats))
        except Exception as exc:
            failures.append(f"flask exception: {exc}")
        finally:
            try:
                server.shutdown()
            except Exception as exc:
                failures.append(f"server shutdown failed: {exc}")
            thread.join(timeout=3.0)
            try:
                shutdown_app(app)
            except Exception as exc:
                failures.append(f"hub close failed: {exc}")
            store.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
