"""End-to-end mock session: win, lose, busy lock, and stop."""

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

from main import CrowFeedApp  # noqa: E402
from mocks.audio import MockAudio  # noqa: E402
from mocks.display import MockDisplay  # noqa: E402
from mocks.button_servo import MockButton, MockServo  # noqa: E402
from config import default_config  # noqa: E402

WIN_GRID = [
    ["peanuts", "peanuts", "peanuts"],
    ["blueberries", "grapes", "mealworms"],
    ["grapes", "mealworms", "blueberries"],
]
LOSE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["blueberries", "grapes", "mealworms"],
    ["grapes", "mealworms", "peanuts"],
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


def read_events(path: Path) -> list[dict]:
    if not path.is_file():
        return []
    events = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if line.strip():
            events.append(json.loads(line))
    return events


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    with tempfile.TemporaryDirectory() as tmp:
        log_path = Path(tmp) / "events.jsonl"
        port = free_port()
        cfg = default_config()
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
                "total_reward_cutoff": 1,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
            }
        )
        app = CrowFeedApp(cfg, mock=True, enable_flask=True, headless=True)
        try:
            app.start()
            check("controller created", app.controller is not None)
            display = app.hardware.display
            audio = app.hardware.audio
            button = app.hardware.button
            servo = app.hardware.servo
            check("real mock display", isinstance(display, MockDisplay))
            check("real mock audio", isinstance(audio, MockAudio))
            check("mock button", isinstance(button, MockButton))
            check("mock servo", isinstance(servo, MockServo))
            check("starts idle", app.controller.state == "idle", app.controller.state)
            check("idle display", getattr(display, "last_state", None) == "idle", str(getattr(display, "last_state", None)))

            wait_health(port)
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/", timeout=3) as response:
                html = response.read().decode("utf-8", errors="replace").lower()
                check("live page loads", response.status == 200)
                check("live page has video", "/video" in html or "<img" in html)
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/cameras", timeout=3) as response:
                payload = json.loads(response.read().decode("utf-8"))
                ids = [item.get("id") for item in (payload.get("cameras") or [])]
                check("mock lists two cameras and display", ids == ["csi", "usb", "display"], str(ids))
                check("mock main camera", payload.get("main") == "csi", str(payload))

            app.controller.force_next_grid(WIN_GRID)
            button.queue_press()
            button.queue_press()
            button.queue_press()
            app.controller.tick()
            check("win returns idle or stopped", app.controller.state in ("idle", "stopped"), app.controller.state)
            check("win dispensed peanuts", servo.dispenses == ["peanuts"], str(servo.dispenses))
            check("win stock peanuts", app.controller.stock.remaining()["peanuts"] == cfg["starting_stock"] - 1)
            check("win total 1", app.controller.stock.total_rewards == 1)
            check("busy did not start second round", app.controller.rounds_played == 1, str(app.controller.rounds_played))
            played = list(getattr(audio, "last_played", []))
            check("spin cue", "spin" in played, str(played))
            check("column stop cue", played.count("column_stop") == 3, str(played))
            check("win cue", "win" in played, str(played))
            check("drop cue", "drop" in played, str(played))
            check("busy cue", "busy" in played, str(played))
            check("cutoff stops after one serving", app.controller.state == "stopped", app.controller.state)
            check(
                "stopped display",
                getattr(display, "last_state", None) == "out_of_food",
                str(getattr(display, "last_state", None)),
            )

            # Cutoff is 1, so a lose cannot be played after the win in this session.
            # Run a second session for lose + busy without hitting cutoff.
        finally:
            app.close()

        events = read_events(log_path)
        types = [event.get("event_type") for event in events]
        check("win logged", "round_win" in types, str(types))
        check("dispense logged", "dispense" in types, str(types))
        check("locked press logged", "locked_press" in types, str(types))

        log_path_lose = Path(tmp) / "lose.jsonl"
        cfg_lose = default_config()
        cfg_lose.update(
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
                "flask_port": free_port(),
                "log_path": str(log_path_lose),
            }
        )
        lose_app = CrowFeedApp(cfg_lose, mock=True, enable_flask=False, headless=True)
        try:
            lose_app.start()
            lose_app.controller.force_next_grid(LOSE_GRID)
            lose_app.hardware.button.queue_press()
            lose_app.controller.tick()
            check("lose returns idle", lose_app.controller.state == "idle", lose_app.controller.state)
            check("lose no dispense", lose_app.hardware.servo.dispenses == [], str(lose_app.hardware.servo.dispenses))
            check("lose stock unchanged", lose_app.controller.stock.remaining()["peanuts"] == cfg_lose["starting_stock"])
            lose_display = lose_app.hardware.display
            check("lose then idle display", getattr(lose_display, "last_state", None) == "idle")
        finally:
            lose_app.close()
        lose_events = read_events(log_path_lose)
        check("lose logged", any(event.get("event_type") == "round_lose" for event in lose_events), str(lose_events))

        stop_log = Path(tmp) / "stop.jsonl"
        cfg_stop = default_config()
        cfg_stop.update(
            {
                "backend": "mock",
                "headless": True,
                "spin_ms": 0,
                "column_stop_gap_ms": 0,
                "result_hold_ms": 0,
                "debounce_ms": 0,
                "total_reward_cutoff": 1,
                "log_path": str(stop_log),
            }
        )
        stop_app = CrowFeedApp(cfg_stop, mock=True, enable_flask=False, headless=True)
        try:
            stop_app.start()
            stop_app.controller.force_next_grid(WIN_GRID)
            stop_app.hardware.button.queue_press()
            stop_app.controller.tick()
            check("stop session halted", stop_app.controller.state == "stopped", stop_app.controller.state)
            before = list(stop_app.hardware.servo.dispenses)
            audio = stop_app.hardware.audio
            if hasattr(audio, "last_played"):
                audio.last_played.clear()
            stop_app.hardware.button.queue_press()
            stop_app.controller.tick()
            check("stopped press no extra dispense", stop_app.hardware.servo.dispenses == before)
            display = stop_app.hardware.display
            check(
                "stopped press emphasizes out of food",
                getattr(display, "last_state", None) == "out_of_food",
                str(getattr(display, "last_state", None)),
            )
            played = list(getattr(audio, "last_played", []))
            check("out of food sound", "out_of_food" in played, str(played))
        finally:
            stop_app.close()
        stop_events = read_events(stop_log)
        check(
            "stopped press logged",
            any(event.get("event_type") == "stopped_press" for event in stop_events),
            str([event.get("event_type") for event in stop_events]),
        )

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
