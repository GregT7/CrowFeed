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
from unittest import mock  # noqa: E402

from network.status import read_netsh, read_nmcli  # noqa: E402
from store import stats as stats_module  # noqa: E402
from store.stats import StatsSampler, read_stats  # noqa: E402

PI_TEMPERATURE_C = 51.5
PI_FREE_MEMORY_BYTES = 900 * 1024 * 1024


def fake_nmcli(command):
    if "--active" in command:
        return "u1:802-11-wireless:wlan0:CrowFeedHotspot\nlo:loopback:lo:lo\n"
    if "802-11-wireless.ssid" in command:
        return "Crow\\:Net\n"
    if "IP4.ADDRESS" in command:
        return "10.42.0.1/24\n"
    return ""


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

    with mock.patch.object(stats_module, "is_raspberry_pi", return_value=False):
        sample = read_stats(network=True)
    check("no stats off a Pi", not sample["is_pi"] and sample["temperature_c"] is None, str(sample))
    check("no memory off a Pi", sample["free_memory_bytes"] is None, str(sample))
    found = read_nmcli(fake_nmcli)
    check("nmcli status", found == {"wifi": "Crow:Net", "ip": "10.42.0.1"}, str(found))
    check("netsh status", read_netsh(lambda _: "    SSID     : Home\n    BSSID    : aa\n") == "Home")
    for patcher in (
        mock.patch.object(stats_module, "is_raspberry_pi", return_value=True),
        mock.patch.object(stats_module, "_pi_temperature_c", return_value=PI_TEMPERATURE_C),
        mock.patch.object(stats_module, "_pi_free_memory_bytes", return_value=PI_FREE_MEMORY_BYTES),
        mock.patch("network.status.network_status", return_value={"wifi": "CrowFeed", "ip": "10.42.0.1"}),
    ):
        patcher.start()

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
        check("hidden grid is not searched", [e["event_type"] for e in text_hits] == ["round_win"], str(text_hits))
        check("hidden keys are not searched", store.query_events(text="remaining_stock") == [])
        check("part is searched", [e["event_type"] for e in store.query_events(text="Servo")] == ["round_win"])
        check("details are searched", len(store.query_events(text="8 rolls left")) == 2)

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

        sampler = StatsSampler(store, interval_s=30)
        sampler.sample_once()
        latest = store.latest_stats()
        check("stats stored", latest is not None, str(latest))
        if latest:
            check("stats temperature", latest["temperature_c"] == PI_TEMPERATURE_C, str(latest))
            check("stats memory", latest["free_memory_bytes"] == PI_FREE_MEMORY_BYTES, str(latest))
            check("stats network", (latest["wifi"], latest["ip"]) == ("CrowFeed", "10.42.0.1"), str(latest))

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
            check("GET /logs/stats temperature", stats.get("temperature_c") == PI_TEMPERATURE_C, str(stats))
            check("GET /logs/stats memory", stats.get("free_memory_bytes") == PI_FREE_MEMORY_BYTES, str(stats))
            check("GET /logs/stats network", stats.get("is_pi") and stats.get("wifi") == "CrowFeed", str(stats))
            with http_get(base + "/logs/stream") as stream:
                line = stream.readline().decode("utf-8")
            streamed = json.loads(line.split(":", 1)[1])
            check("stream network", streamed.get("ip") == "10.42.0.1" and streamed.get("is_pi"), str(streamed))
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
