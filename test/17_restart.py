"""POST /restart reopens the game in-process and resumes where it left off."""

from __future__ import annotations

import json
import os
import shutil
import socket
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path

os.environ.setdefault("SDL_VIDEODRIVER", "dummy")
os.environ.setdefault("SDL_AUDIODRIVER", "dummy")
os.environ.setdefault("CROWFEED_HEADLESS", "1")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

import main as machine  # noqa: E402
from config import load_config, save_config  # noqa: E402
from slot_game.round import RoundController  # noqa: E402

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


def wait_for(predicate, timeout: float = 10.0) -> bool:
    deadline = time.time() + timeout
    while time.time() < deadline:
        try:
            if predicate():
                return True
        except Exception:
            pass
        time.sleep(0.05)
    return False


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    # A changed roll_limit shifts the rolls left by the same amount.
    base_cfg = {"spin_ms": 0, "roll_limit": 10, "starting_stock": 10, "total_reward_cutoff": 40}
    first = RoundController(dict(base_cfg))
    first.force_next_grid(WIN_GRID)
    first.on_press()
    saved = json.loads(json.dumps(first.snapshot()))
    check("snapshot rounds", saved["rounds_played"] == 1 and saved["rolls_left"] == 9, str(saved))
    for new_limit, expected in ((10, 9), (15, 14), (5, 4), (1, 0)):
        again = RoundController({**base_cfg, "roll_limit": new_limit})
        again.restore(saved)
        again.resume_session()
        check(f"rolls left at limit {new_limit}", again.rolls_left == expected, str(again.rolls_left))
        check(f"state at limit {new_limit}", again.state == ("stopped" if expected == 0 else "idle"), again.state)
        check("restored stock", again.stock.remaining() == saved["stock"], str(again.stock.remaining()))
        check("restored rewards", again.stock.total_rewards == 1, str(again.stock.total_rewards))
        check("restored grid", again.grid == WIN_GRID, str(again.grid))
        check("restored rounds", again.rounds_played == 1, str(again.rounds_played))

    bigger = RoundController({**base_cfg, "starting_stock": 12})
    bigger.restore(saved)
    check("starting_stock shift", bigger.stock.remaining()["peanuts"] == 11, str(bigger.stock.remaining()))

    check("loaded shift", bigger.stock.loaded()["peanuts"] == 12, str(bigger.stock.loaded()))

    first.stock.set_remaining("grapes", 7)
    first.stock.apply_dispense("grapes")
    first.stock.set_remaining("grapes", 6)  # An unchanged count is not a refill.
    refilled = RoundController(dict(base_cfg))
    refilled.restore(json.loads(json.dumps(first.snapshot())))
    check("loaded survives restart", refilled.stock.loaded()["grapes"] == 7, str(refilled.stock.loaded()))
    check("remaining survives restart", refilled.stock.remaining()["grapes"] == 6)

    with tempfile.TemporaryDirectory() as tmp:
        config_path = Path(tmp) / "config.json"
        shutil.copy(ROOT / "config.json", config_path)
        port = free_port()
        cfg = load_config(config_path)
        cfg.update(
            {
                "spin_ms": 0,
                "column_stop_gap_ms": 0,
                "result_hold_ms": 0,
                "debounce_ms": 0,
                "flask_host": "127.0.0.1",
                "flask_port": port,
                "log_path": str(Path(tmp) / "events.jsonl"),
                "mute": True,
            }
        )
        save_config(cfg, config_path)
        state_path = machine.resume_path(cfg)
        check("state file beside db", state_path.parent == Path(tmp), str(state_path))

        apps: list = []
        saved_before_close: list = []

        class Watched(machine.CrowFeedApp):
            def __init__(self, *args, **kwargs):
                super().__init__(*args, **kwargs)
                apps.append(self)

            def close(self):
                if self.restart_requested and state_path.exists():
                    saved_before_close.append(json.loads(state_path.read_text(encoding="utf-8")))
                super().close()

        base = f"http://127.0.0.1:{port}"

        def ready(index: int) -> bool:
            return (
                len(apps) > index
                and apps[index]._started
                and http_json(base + "/settings", timeout=1)[0] == 200
            )

        def drive() -> None:
            try:
                check("first app up", wait_for(lambda: ready(0)))
                old = apps[0]
                check("first app animates", wait_for(lambda: "start" in old.hardware.audio.last_played))
                with old._lock:
                    old.controller.on_press()
                    before = old.controller.snapshot()
                check("played a round", before["rounds_played"] == 1, str(before))
                server = old._http_server

                status, body = http_json(
                    base + "/settings",
                    method="PUT",
                    payload={"display_width": 1280, "display_height": 720, "roll_limit": 12},
                )
                check("PUT before restart", status == 200, str(body))
                with old._lock:
                    before = old.controller.snapshot()

                status, body = http_json(base + "/restart", method="POST")
                check("POST /restart answers", status == 200 and body.get("ok") is True, f"{status} {body}")

                check("second app up", wait_for(lambda: ready(1)))
                new = apps[1]
                check("new app instance", new is not old)
                check("old app closed", old.controller is None and old._http_server is None)
                check("old socket released", server.socket.fileno() == -1, str(server.socket.fileno()))
                check("state saved before close", saved_before_close == [before], str(saved_before_close))
                check("state file consumed", not state_path.exists())
                check("same CLI args", new.mock and new.config.get("headless") and new.force_grid_value == WIN_GRID)
                check("re-read config", new.hardware.display.width == 1280, str(new.hardware.display.width))

                with new._lock:
                    after = new.controller.snapshot()
                    state = new.controller.state
                check("state restored", after == before, f"{after} != {before}")
                check("rolls after limit change", after["rolls_left"] == 11, str(after["rolls_left"]))
                check("resumed idle", state == "idle", state)
                played = list(new.hardware.audio.last_played)
                check("no opening animation", "start" not in played and "count" not in played, str(played))

                status, body = http_json(base + "/stock")
                check("stock over HTTP", body.get("total_rewards") == 1, str(body))

                # A second restart on the same port works too.
                status, _ = http_json(base + "/restart", method="POST")
                check("second restart answers", status == 200, str(status))
                check("third app up", wait_for(lambda: ready(2)))
                with apps[2]._lock:
                    check("still restored", apps[2].controller.snapshot() == before)
            except Exception as exc:
                failures.append(f"exception: {exc!r}")
            finally:
                wait_for(lambda: bool(apps), timeout=5)
                for app in apps:
                    app.request_stop()

        original = machine.CrowFeedApp
        machine.CrowFeedApp = Watched
        driver = threading.Thread(target=drive, daemon=True)
        driver.start()
        try:
            code = machine.main(
                ["--mock", "--headless", "--config", str(config_path), "--force-grid", json.dumps(WIN_GRID)]
            )
        finally:
            machine.CrowFeedApp = original
        driver.join(timeout=10)
        check("main exits cleanly", code == 0, str(code))
        check("three apps ran", len(apps) == 3, str(len(apps)))

        events = [json.loads(line) for line in (Path(tmp) / "events.jsonl").read_text(encoding="utf-8").splitlines()]
        starts = [event for event in events if "session_start" in json.dumps(event)]
        check("logged resumes", len(starts) == 3 and "resumed" in json.dumps(starts[1]), str(starts))

        from mocks.camera import MockCamera
        from mocks.mic import MockMic
        from live_view.server import create_app, shutdown_app

        bare = create_app(
            camera=MockCamera(width=160, height=120, fps=10),
            mic=MockMic(sample_rate=16000, chunk_ms=40),
            recordings_dir=Path(tmp) / "recordings",
        )
        try:
            response = bare.test_client().post("/restart")
            check("restart unavailable", response.status_code == 503, str(response.status_code))
        finally:
            shutdown_app(bare)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
