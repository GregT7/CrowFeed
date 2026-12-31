"""US-L08: the machine reads and writes operator settings over HTTP."""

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

from config import load_config  # noqa: E402
from main import CrowFeedApp  # noqa: E402
from slot_game.slot import detect_wins  # noqa: E402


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
            body = json.loads(response.read().decode("utf-8"))
            return response.status, body
    except urllib.error.HTTPError as exc:
        body = json.loads(exc.read().decode("utf-8"))
        return exc.code, body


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
                "debounce_ms": 0,
                "win_rate": 75,
                "total_reward_cutoff": 40,
                "roll_limit": 10,
                "foods": ["peanuts", "blueberries", "grapes", "mealworms"],
                "win_diagonal": False,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(log_path),
            }
        )
        app = CrowFeedApp(
            cfg,
            mock=True,
            enable_flask=True,
            headless=True,
            config_path=config_path,
        )
        try:
            app.start()
            wait_health(port)
            base = f"http://127.0.0.1:{port}"

            with urllib.request.urlopen(base + "/", timeout=3) as response:
                html = response.read().decode("utf-8", errors="replace").lower()
                check("live page still loads", response.status == 200)
                check("live page still has video", "/video" in html or "<img" in html)

            status, body = http_json(base + "/settings")
            check("GET /settings status", status == 200, str(status))
            check("GET win_rate", body.get("win_rate") == 75, str(body))
            check("GET cutoff", body.get("total_reward_cutoff") == 40, str(body))
            check("GET foods", body.get("foods") == ["peanuts", "blueberries", "grapes", "mealworms"], str(body))
            check("GET diagonal off", body.get("win_diagonal") is False, str(body))
            check("GET roll_limit", body.get("roll_limit") == 10, str(body))
            check("settings exclude stock", "stock" not in body and "total_rewards" not in body, str(body))

            starting = app.controller.stock.starting_stock
            foods = ("peanuts", "blueberries", "grapes", "mealworms")
            status, body = http_json(base + "/stock")
            expected = {
                "ok": True,
                "stock": {food: starting for food in foods},
                "loaded": {food: starting for food in foods},
                "starting_stock": starting,
                "total_rewards": 0,
            }
            check("GET /stock", status == 200 and body == expected, str(body))
            with app._lock:
                app.controller.stock.apply_dispense("peanuts")
                app.controller.stock.apply_dispense("blueberries")

            status, body = http_json(
                base + "/settings",
                method="PUT",
                payload={
                    "win_rate": 20,
                    "foods": ["peanuts", "grapes"],
                    "win_vertical": True,
                    "win_horizontal": False,
                    "win_diagonal": True,
                    "total_reward_cutoff": 12,
                    "roll_limit": 7,
                },
            )
            check("PUT /settings status", status == 200, str(body))
            check("PUT win_rate", body.get("win_rate") == 20, str(body))
            check("applied win_rate", app.controller.win_rate == 20, str(app.controller.win_rate))
            check("applied cutoff", app.controller.stock.cutoff == 12, str(app.controller.stock.cutoff))
            check("applied foods", app.controller.stock.foods == ("peanuts", "grapes"), str(app.controller.stock.foods))
            check("applied diagonal", app.controller.win_diagonal is True)
            check("applied horizontal off", app.controller.win_horizontal is False)
            check("applied roll_limit", app.controller.roll_limit == 7, str(app.controller.roll_limit))

            saved = load_config(config_path)
            check("persisted win_rate", saved.get("win_rate") == 20, str(saved.get("win_rate")))
            check("persisted foods", saved.get("foods") == ["peanuts", "grapes"], str(saved.get("foods")))
            check("persisted cutoff", saved.get("total_reward_cutoff") == 12, str(saved.get("total_reward_cutoff")))
            check("persisted diagonal", saved.get("win_diagonal") is True)
            check("persisted roll_limit", saved.get("roll_limit") == 7, str(saved.get("roll_limit")))
            check("kept flask_port", saved.get("flask_port") == 5000, str(saved.get("flask_port")))
            check("stock not persisted", "stock" not in saved and "total_rewards" not in saved, str(saved))

            status, body = http_json(base + "/stock")
            expected["stock"]["peanuts"] = starting - 1
            expected["stock"]["blueberries"] = starting - 1
            expected["total_rewards"] = 2
            check("GET /stock after dispense", status == 200 and body == expected, str(body))

            status, body = http_json(
                base + "/settings",
                method="PUT",
                payload={"spin_ms": 3000, "display_width": 1280, "mute": True},
            )
            check("PUT machine settings", status == 200, str(body))
            check("applied spin_ms", app.controller.spin_ms == 3000, str(app.controller.spin_ms))
            status, body = http_json(
                base + "/settings",
                method="PUT",
                payload={"spin_ms": 7500.0, "column_stop_gap_ms": 2500.4},
            )
            check("PUT decimal timing", status == 200, str(body))
            check("applied decimal spin_ms", app.controller.spin_ms == 7500, str(app.controller.spin_ms))
            check(
                "applied rounded gap",
                app.controller.column_stop_gap_ms == 2500,
                str(app.controller.column_stop_gap_ms),
            )
            status, body = http_json(
                base + "/stock",
                method="PUT",
                payload={"stock": {"peanuts": 4, "grapes": 6}},
            )
            check("PUT stock", status == 200 and body.get("stock", {}).get("peanuts") == 4, str(body))
            check("stock grapes", body.get("stock", {}).get("grapes") == 6, str(body))
            check("loaded follows edit", body.get("loaded", {}).get("grapes") == 6, str(body))
            check("loaded kept for others", body.get("loaded", {}).get("blueberries") == starting, str(body))
            check("applied mute", app.hardware.audio.muted is True)
            saved = load_config(config_path)
            check("persisted display_width", saved.get("display_width") == 1280, str(saved.get("display_width")))
            status, body = http_json(base + "/settings", method="PUT", payload={"display_width": 10})
            check("reject tiny display", status == 400, str(status))

            status, body = http_json(base + "/settings", method="PUT", payload={"foods": ["peanuts"]})
            check("allow one food", status == 200, str(body))
            check("applied one food", body.get("foods") == ["peanuts"], str(body))
            status, body = http_json(base + "/settings", method="PUT", payload={"foods": []})
            check("reject no foods", status == 400, str(status))

            diag = [
                ["peanuts", "blueberries", "grapes"],
                ["blueberries", "peanuts", "mealworms"],
                ["grapes", "mealworms", "peanuts"],
            ]
            check("diagonal detected with new rules", detect_wins(diag, diagonal=True) != [])

            from mocks.camera import MockCamera
            from mocks.mic import MockMic
            from live_view.server import create_app, shutdown_app

            bare = create_app(
                camera=MockCamera(width=160, height=120, fps=10),
                mic=MockMic(sample_rate=16000, chunk_ms=40),
                recordings_dir=Path(tmp) / "recordings",
            )
            try:
                response = bare.test_client().get("/stock")
                check("GET /stock unavailable", response.status_code == 503, str(response.status_code))
            finally:
                shutdown_app(bare)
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
