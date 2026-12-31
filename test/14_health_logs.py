"""GET /logs reads events.jsonl; health checks write part events; ?part= filters."""

from __future__ import annotations

import json
import os
import socket
import sys
import tempfile
import time
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))
sys.path.insert(0, str(ROOT / "test"))

from config import default_config  # noqa: E402
from live_view.logs import event_matches_part, query_events, write_health_events  # noqa: E402
from live_view.parts import PARTS  # noqa: E402
from main import CrowFeedApp  # noqa: E402


def free_port() -> int:
    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def http_json(url: str, timeout: float = 5.0):
    with urllib.request.urlopen(url, timeout=timeout) as response:
        payload = json.loads(response.read().decode("utf-8"))
        return response.status, payload


def wait_health(base: str, timeout: float = 5.0) -> None:
    deadline = time.time() + timeout
    last_error = None
    while time.time() < deadline:
        try:
            status, payload = http_json(base + "/health", timeout=0.5)
            if status == 200 and payload.get("ok"):
                return
        except Exception as exc:
            last_error = exc
            time.sleep(0.05)
    raise RuntimeError(f"server did not start: {last_error}")


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        log_path = Path(tmp) / "events.jsonl"
        write_health_events(
            log_path,
            [
                {"name": "camera", "ok": True, "detail": "camera working"},
                {"name": "mic", "ok": False, "detail": "no samples"},
            ],
        )
        log_path.write_text(
            log_path.read_text(encoding="utf-8")
            + json.dumps(
                {
                    "timestamp": "2026-12-29T00:00:00+00:00",
                    "event_type": "dispense",
                    "foods_dispensed": ["peanuts"],
                    "locked_press": False,
                    "stopped_press": False,
                }
            )
            + "\n"
            + json.dumps(
                {
                    "timestamp": "2026-12-29T00:00:01+00:00",
                    "event_type": "locked_press",
                    "foods_dispensed": [],
                    "locked_press": True,
                    "stopped_press": False,
                }
            )
            + "\n",
            encoding="utf-8",
        )
        camera_events = query_events(log_path, part="camera")
        check("camera filter count", len(camera_events) == 1, str(camera_events))
        check(
            "camera filter part",
            camera_events and camera_events[0].get("part") == "camera",
            str(camera_events),
        )
        servo_events = query_events(log_path, part="servo")
        check("dispense matches servo", any(e.get("event_type") == "dispense" for e in servo_events), str(servo_events))
        button_events = query_events(log_path, part="button")
        check(
            "locked press matches button",
            any(e.get("event_type") == "locked_press" for e in button_events),
            str(button_events),
        )
        check(
            "dispense is not a camera event",
            not event_matches_part({"event_type": "dispense", "foods_dispensed": ["peanuts"]}, "camera"),
        )

        port = free_port()
        cfg = default_config()
        cfg.update(
            {
                "backend": "mock",
                "headless": True,
                "lock_during_sound": False,
                "start_ms": 20,
                "end_ms": 20,
                "roll_count_step_ms": 1,
                "roll_count_hold_ms": 1,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True)
        try:
            app.start()
            base = f"http://127.0.0.1:{port}"
            wait_health(base)

            status, report = http_json(base + "/health/parts")
            check("health parts status", status == 200, str(status))
            check("mock parts ok", report.get("ok") is True, str(report))
            names = [item.get("name") for item in report.get("parts", [])]
            check("all MVP parts", names == list(PARTS), str(names))

            status, payload = http_json(base + "/logs")
            check("GET /logs status", status == 200, str(status))
            events = payload.get("events")
            check("logs events list", isinstance(events, list) and events, str(payload))
            types = [item.get("event_type") for item in events] if isinstance(events, list) else []
            check("health checks logged", "health_check" in types, str(types))
            parts_logged = {
                item.get("part")
                for item in events
                if isinstance(item, dict) and item.get("event_type") == "health_check"
            }
            check("each part logged", set(PARTS) <= parts_logged, str(parts_logged))

            status, filtered = http_json(base + "/logs?part=camera")
            check("filtered status", status == 200, str(status))
            cam = filtered.get("events") if isinstance(filtered, dict) else None
            check("camera filter nonempty", isinstance(cam, list) and cam, str(filtered))
            if isinstance(cam, list):
                check(
                    "camera filter only camera",
                    all(event_matches_part(item, "camera") for item in cam),
                    str(cam),
                )
                check(
                    "camera filter drops mic",
                    all(item.get("part") != "mic" for item in cam),
                    str(cam),
                )
        finally:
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
