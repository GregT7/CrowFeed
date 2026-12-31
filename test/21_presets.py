"""CRFD-50: named presets match saved settings, or mode is custom."""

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

from config import PRESET_MAPS, apply_preset, match_mode, operator_settings  # noqa: E402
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


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    defaults = operator_settings({})
    check("empty config is full", defaults["mode"] == "full", str(defaults))
    check("default foods stay", defaults["foods"] == ["peanuts", "blueberries", "grapes", "mealworms"])

    for name, mapped in PRESET_MAPS.items():
        filled = apply_preset(defaults, name)
        check(f"{name} apply matches", match_mode(filled) == name, str(filled))
        if name != "full":
            check(f"{name} peanuts only", filled["foods"] == ["peanuts"], str(filled["foods"]))

    full_foods = apply_preset({**defaults, "foods": ["grapes", "mealworms"]}, "full")
    check("full keeps saved foods", full_foods["foods"] == ["grapes", "mealworms"], str(full_foods["foods"]))
    check("full with other foods", match_mode(full_foods) == "full", str(full_foods))

    for name in ("short_slot", "full"):
        other = {**apply_preset(defaults, name), "pay_food": "grapes"}
        check(f"{name} ignores pay_food", match_mode(other) == name, str(other))
    other = {**apply_preset(defaults, "button_pay"), "pay_food": "grapes"}
    check("button_pay checks pay_food", match_mode(other) == "custom", str(other))

    custom = apply_preset(defaults, "button_pay")
    custom["sound_lose"] = True
    check("edit leaves custom", match_mode(custom) == "custom", str(custom))

    with tempfile.TemporaryDirectory() as tmp:
        config_path = Path(tmp) / "config.json"
        shutil.copy(ROOT / "config.json", config_path)
        log_path = Path(tmp) / "events.jsonl"
        port = free_port()
        cfg = json.loads(config_path.read_text(encoding="utf-8"))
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
            status, body = http_json(f"http://127.0.0.1:{port}/settings")
            check("GET /settings", status == 200, str(body))
            check("GET reports mode", "mode" in body, str(body))

            tray = apply_preset(operator_settings(cfg), "tray")
            payload = {key: tray[key] for key in tray if key != "mode"}
            status, body = http_json(
                f"http://127.0.0.1:{port}/settings",
                method="PUT",
                payload=payload,
            )
            check("PUT tray status", status == 200, str(body))
            check("PUT tray mode", body.get("mode") == "tray", str(body))
            check("PUT tray foods", body.get("foods") == ["peanuts"], str(body))
            check("applied tray action", app.controller.button_action == "none", str(app.controller.button_action))

            status, body = http_json(
                f"http://127.0.0.1:{port}/settings",
                method="PUT",
                payload={"sound_lose": True},
            )
            check("PUT custom status", status == 200, str(body))
            check("saved snapshot is custom", body.get("mode") == "custom", str(body))

            status, body = http_json(
                f"http://127.0.0.1:{port}/settings",
                method="PUT",
                payload={"foods": ["peanuts"]},
            )
            check("one food still allowed", status == 200 and body.get("foods") == ["peanuts"], str(body))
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
