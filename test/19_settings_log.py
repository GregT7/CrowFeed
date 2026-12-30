"""CRFD-48: session start and settings save log the full settings snapshot."""

from __future__ import annotations

import json
import os
import shutil
import socket
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from config import SOUND_FLAGS, load_config  # noqa: E402
from main import CrowFeedApp  # noqa: E402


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


def http_json(url: str, method: str = "GET", payload=None, timeout: float = 5.0):
    data = None if payload is None else json.dumps(payload).encode("utf-8")
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def read_events(path: Path) -> list[dict]:
    events = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            events.append(json.loads(line))
    return events


REQUIRED = (
    "win_rate",
    "foods",
    "pay_food",
    "button_action",
    "play_start",
    "play_count",
    "play_end",
    "spin_ms",
    "column_stop_gap_ms",
    "result_pause_ms",
    "win_highlight_ms",
    "win_popup_ms",
    *SOUND_FLAGS,
)


def _has_snapshot(event: dict) -> tuple[bool, str]:
    settings = event.get("settings")
    if not isinstance(settings, dict):
        return False, str(event)
    missing = [key for key in REQUIRED if key not in settings]
    return not missing, str(missing or settings)


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        config_path = Path(tmp) / "config.json"
        shutil.copy(ROOT / "config.json", config_path)
        log_path = Path(tmp) / "events.jsonl"
        port = free_port()
        cfg = load_config(config_path)
        cfg.update(
            {
                "backend": "mock",
                "headless": True,
                "spin_ms": 0,
                "column_stop_gap_ms": 0,
                "result_hold_ms": 0,
                "result_pause_ms": 0,
                "win_highlight_ms": 0,
                "win_popup_ms": 0,
                "start_ms": 0,
                "end_ms": 0,
                "roll_count_step_ms": 0,
                "roll_count_hold_ms": 0,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True, config_path=config_path)
        try:
            app.start()
            wait_health(port)
            events = read_events(log_path)
            starts = [event for event in events if event.get("event_type") == "session_start"]
            check("session_start logged", len(starts) == 1, str(events))
            if starts:
                ok, detail = _has_snapshot(starts[0])
                check("session_start settings snapshot", ok, detail)
                check("session_start still has mock", starts[0].get("mock") is True, str(starts[0]))
                check("session_start foods", starts[0].get("settings", {}).get("foods") == cfg["foods"], str(starts[0]))

            status, body = http_json(
                f"http://127.0.0.1:{port}/settings",
                method="PUT",
                payload={"win_rate": 40, "pay_food": "grapes", "sound_lose": False, "button_action": "pay"},
            )
            check("settings save status", status == 200, str(body))
            events = read_events(log_path)
            saves = [event for event in events if event.get("event_type") == "settings_save"]
            check("settings_save logged", len(saves) == 1, str([e.get("event_type") for e in events]))
            if saves:
                ok, detail = _has_snapshot(saves[0])
                check("settings_save snapshot", ok, detail)
                settings = saves[0].get("settings") or {}
                check("saved win_rate", settings.get("win_rate") == 40, str(settings))
                check("saved pay_food", settings.get("pay_food") == "grapes", str(settings))
                check("saved sound_lose", settings.get("sound_lose") is False, str(settings))
                check("saved button_action", settings.get("button_action") == "pay", str(settings))
        except Exception as exc:
            failures.append(f"exception: {exc}")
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
