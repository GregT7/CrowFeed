"""US-L12: mock laptop serves live log snapshots the phone can follow."""

from __future__ import annotations

import json
import os
import socket
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import load_config  # noqa: E402
from main import CrowFeedApp  # noqa: E402
from store.stats import WINDOWS_FREE_MEMORY_BYTES, WINDOWS_TEMPERATURE_C  # noqa: E402

WIN_GRID = [
    ["peanuts", "peanuts", "peanuts"],
    ["blueberries", "grapes", "mealworms"],
    ["grapes", "mealworms", "blueberries"],
]


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def wait_health(port: int, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    url = f"http://127.0.0.1:{port}/health"
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(url, timeout=0.5) as response:
                if response.status == 200:
                    return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"Flask live view did not start: {last_error}")


def read_json(url: str) -> dict:
    with urllib.request.urlopen(url, timeout=5) as response:
        return json.loads(response.read().decode("utf-8"))


def read_sse_payload(response, timeout: float = 5.0) -> dict:
    deadline = time.time() + timeout
    data_lines = []
    while time.time() < deadline:
        raw = response.fp.readline()
        if not raw:
            break
        line = raw.decode("utf-8")
        if line in ("\n", "\r\n"):
            if data_lines:
                payload = "".join(data_lines)
                return json.loads(payload)
            continue
        if line.startswith("data:"):
            data_lines.append(line[5:].strip())
    raise RuntimeError("timed out waiting for a live log snapshot")


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        log_path = Path(tmp) / "events.jsonl"
        port = free_port()
        cfg = load_config()
        cfg.update(
            {
                "backend": "mock",
                "headless": True,
                "spin_ms": 40,
                "column_stop_gap_ms": 10,
                "result_hold_ms": 20,
                "result_pause_ms": 10,
                "win_highlight_ms": 10,
                "win_popup_ms": 10,
                "lock_during_sound": False,
                "start_ms": 20,
                "end_ms": 20,
                "roll_count_step_ms": 1,
                "roll_count_hold_ms": 1,
                "debounce_ms": 0,
                "win_rate": 0,
                "total_reward_cutoff": 10,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
                "stats_interval_s": 0.4,
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True)
        stream = None
        try:
            app.start()
            wait_health(port)
            base = f"http://127.0.0.1:{port}"

            logs = read_json(base + "/logs")
            types = [event.get("event_type") for event in logs.get("events") or []]
            check("mock start writes session_start", "session_start" in types, str(types))

            stats = read_json(base + "/logs/stats")
            check("mock stats temperature", stats.get("temperature_c") == WINDOWS_TEMPERATURE_C, str(stats))
            check("mock stats memory", stats.get("free_memory_bytes") == WINDOWS_FREE_MEMORY_BYTES, str(stats))

            stream = urllib.request.urlopen(base + "/logs/stream", timeout=8)
            stream.fp.raw._sock.settimeout(5)
            check(
                "stream content type",
                "text/event-stream" in (stream.headers.get("Content-Type") or ""),
                str(stream.headers.get("Content-Type")),
            )
            first = read_sse_payload(stream)
            check("stream snapshot ok", first.get("ok") is True, str(first))
            check(
                "stream has session_start",
                any(event.get("event_type") == "session_start" for event in first.get("events") or []),
                str(first.get("events")),
            )
            check("stream temperature", first.get("temperature_c") == WINDOWS_TEMPERATURE_C, str(first))
            check("stream memory", first.get("free_memory_bytes") == WINDOWS_FREE_MEMORY_BYTES, str(first))

            app.controller.force_next_grid(WIN_GRID)
            app.hardware.button.queue_press()
            app.controller.tick()

            saw_win = False
            deadline = time.time() + 5.0
            latest = first
            while time.time() < deadline:
                latest = read_sse_payload(stream, timeout=max(0.2, deadline - time.time()))
                types = [event.get("event_type") for event in latest.get("events") or []]
                if "round_win" in types:
                    saw_win = True
                    break
            check("stream shows new round_win", saw_win, str(latest))

            filtered = urllib.request.urlopen(base + "/logs/stream?event_type=round_win", timeout=8)
            try:
                snap = read_sse_payload(filtered)
                kinds = [event.get("event_type") for event in snap.get("events") or []]
                check("stream keeps event_type filter", kinds and all(kind == "round_win" for kind in kinds), str(kinds))
            finally:
                filtered.close()

            session = next(event for event in first["events"] if event.get("event_type") == "session_start")
            started = datetime.fromisoformat(session["timestamp"])
            offset = timezone(timedelta(hours=-6))
            query = urllib.parse.urlencode(
                {
                    "since": (started - timedelta(seconds=1)).astimezone(offset).isoformat(),
                    "until": started.isoformat().replace("+00:00", "Z"),
                    "text": "session start",
                }
            )
            ranged = urllib.request.urlopen(base + "/logs/stream?" + query, timeout=8)
            try:
                snap = read_sse_payload(ranged)
                kinds = [event.get("event_type") for event in snap.get("events") or []]
                check("stream keeps range and readable search", kinds == ["session_start"], str(kinds))
            finally:
                ranged.close()

            query = urllib.parse.urlencode({"until": (started - timedelta(seconds=1)).isoformat()})
            early = urllib.request.urlopen(base + "/logs/stream?" + query, timeout=8)
            try:
                snap = read_sse_payload(early)
                check("stream keeps until filter", snap.get("events") == [], str(snap.get("events")))
            finally:
                early.close()

            polled = read_json(base + "/logs")
            check(
                "GET /logs still lists the win",
                any(event.get("event_type") == "round_win" for event in polled.get("events") or []),
                str(polled),
            )
        except Exception as exc:
            failures.append(f"live logs exception: {exc}")
        finally:
            if stream is not None:
                try:
                    stream.close()
                except Exception:
                    pass
            app.close()

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
