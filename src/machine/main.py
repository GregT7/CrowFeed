"""Starts CrowFeed: the slot machine, plus the live view web page."""

from __future__ import annotations

import argparse
import json
import signal
import sys
import threading
import time
from pathlib import Path
from typing import Optional

from config import (
    DEFAULT_CONFIG_PATH,
    REPO_ROOT,
    load_config,
    normalize_settings,
    operator_settings,
    save_config,
)
from hardware import create_hardware, wants_mocks
from live_view.server import create_app, shutdown_app
from slot_game.log import EventLog
from slot_game.round import RoundController
from slot_game.slot import FOODS, force_grid
from slot_game.stock import Stock
from store.sqlite_store import Store
from store.stats import StatsSampler


def parse_force_grid(text: str):
    """Parse a 3x3 bench grid from JSON or nine comma-separated foods."""
    raw = (text or "").strip()
    if not raw:
        raise ValueError("empty --force-grid value")
    if raw.startswith("["):
        data = json.loads(raw)
        return force_grid(data)
    parts = [item.strip() for item in raw.replace(";", ",").split(",") if item.strip()]
    if len(parts) != 9:
        raise ValueError(
            "--force-grid needs JSON 3x3 or nine comma-separated foods, "
            f"got {len(parts)} values"
        )
    grid = [parts[0:3], parts[3:6], parts[6:9]]
    return force_grid(grid)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="CrowFeed MVP slot machine and Flask live view.",
    )
    parser.add_argument(
        "--mock",
        action="store_true",
        help="Use the mock devices in test/mocks instead of Pi hardware.",
    )
    parser.add_argument(
        "--force-grid",
        metavar="GRID",
        help=(
            "Bench helper: force every settled 3x3 result. "
            "JSON rows or nine comma-separated foods."
        ),
    )
    parser.add_argument(
        "--win-rate",
        type=float,
        metavar="N",
        help="Override config win_rate (0-100) for this run.",
    )
    parser.add_argument(
        "--cutoff",
        type=int,
        metavar="N",
        help="Override config total_reward_cutoff for this run.",
    )
    parser.add_argument(
        "--rolls",
        type=int,
        metavar="N",
        help="Override config roll_limit for this run.",
    )
    parser.add_argument(
        "--config",
        default=str(DEFAULT_CONFIG_PATH),
        help="Path to config.json.",
    )
    parser.add_argument(
        "--headless",
        action="store_true",
        help="Render the mock display offscreen.",
    )
    parser.add_argument(
        "--mute",
        action="store_true",
        help="Start with game sounds off. In the mock window, M toggles them.",
    )
    parser.add_argument(
        "--no-flask",
        action="store_true",
        help="Run the slot app without the Flask live view.",
    )
    return parser


def apply_cli_overrides(config: dict, args: argparse.Namespace) -> dict:
    cfg = dict(config)
    if args.win_rate is not None:
        cfg["win_rate"] = float(args.win_rate)
    if args.cutoff is not None:
        cfg["total_reward_cutoff"] = int(args.cutoff)
    if args.rolls is not None:
        cfg["roll_limit"] = int(args.rolls)
    if args.mock:
        cfg["backend"] = "mock"
    if args.headless:
        cfg["headless"] = True
    if args.mute:
        cfg["mute"] = True
    return cfg


def _log_path(config: dict) -> Path:
    raw = Path(str(config.get("log_path", "logs/events.jsonl")))
    if raw.is_absolute():
        return raw
    return REPO_ROOT / raw


def _db_path(config: dict, log_path: Path) -> Path:
    configured_log = Path(str(config.get("log_path", "logs/events.jsonl")))
    raw = config.get("db_path")
    # Bench tests point log_path at a temp file. Keep SQLite beside that log
    # unless the caller also passed an absolute db_path.
    if configured_log.is_absolute() and (not raw or not Path(str(raw)).is_absolute()):
        return log_path.parent / "crowfeed.sqlite"
    if raw:
        path = Path(str(raw))
        return path if path.is_absolute() else REPO_ROOT / path
    return REPO_ROOT / "data" / "crowfeed.sqlite"


class CrowFeedApp:
    """Owns the devices, the round controller, and the optional live view server."""

    def __init__(
        self,
        config: dict,
        mock: bool,
        force_grid_value=None,
        enable_flask: bool = True,
        headless: Optional[bool] = None,
        config_path=None,
    ):
        self.config = dict(config)
        self.config_path = Path(config_path) if config_path is not None else DEFAULT_CONFIG_PATH
        self.mock = bool(mock)
        self.force_grid_value = force_grid_value
        self.enable_flask = bool(enable_flask)
        if headless is not None:
            self.config["headless"] = bool(headless)
        self.hardware = None
        self.controller = None
        self.log = None
        self.store = None
        self.stats = None
        self.flask_app = None
        self._http_server = None
        self._http_thread = None
        self._stop = threading.Event()
        self._lock = threading.Lock()
        self._started = False

    def start(self) -> None:
        if self._started:
            return
        self.hardware = create_hardware(self.config, mock=self.mock)
        stock = Stock(
            starting_stock=int(self.config.get("starting_stock", 10)),
            cutoff=int(self.config.get("total_reward_cutoff", 40)),
            foods=self.config.get("foods") or FOODS,
        )
        log_path = _log_path(self.config)
        self.store = Store(_db_path(self.config, log_path))
        self.log = EventLog(log_path, store=self.store)
        mock_stats = True if self.mock else None
        self.stats = StatsSampler(
            self.store,
            interval_s=float(self.config.get("stats_interval_s", 5)),
            mock=mock_stats,
        )
        self.stats.start()
        self.controller = RoundController(
            self.config,
            stock=stock,
            display=self.hardware.display,
            audio=self.hardware.audio,
            button=self.hardware.button,
            servo=self.hardware.servo,
            log=self.log,
        )
        self.controller.on_wait = self._poll_keys
        if self.force_grid_value is not None:
            self.controller.force_next_grid(self.force_grid_value)
        if self.enable_flask:
            self._start_flask()
        self._started = True
        with self._lock:
            self.controller.start_session()
            if self.log is not None:
                self.log.write(
                    "session_start",
                    extra={"mock": self.mock, "rolls_left": self.controller.rolls_left},
                )

    def _start_flask(self) -> None:
        from werkzeug.serving import make_server

        cameras = getattr(self.hardware, "cameras", None)
        self.flask_app = create_app(
            camera=self.hardware.camera,
            cameras=cameras,
            mic=self.hardware.mic,
            recordings_dir=REPO_ROOT / "recordings",
            log_path=_log_path(self.config),
            store=self.store,
            hardware=self.hardware,
            display=self.hardware.display,
            audio=self.hardware.audio,
            get_settings=self.get_settings,
            put_settings=self.put_settings,
            mock=self.mock,
            get_stock=self.get_stock,
        )
        host = str(self.config.get("flask_host", "0.0.0.0"))
        port = int(self.config.get("flask_port", 5000))
        self._http_server = make_server(host, port, self.flask_app, threaded=True)
        self._http_thread = threading.Thread(
            target=self._http_server.serve_forever,
            name="crowfeed-flask",
            daemon=True,
        )
        self._http_thread.start()
        print(f"CrowFeed live view: http://127.0.0.1:{port}/", flush=True)

    def request_stop(self, *_args) -> None:
        self._stop.set()

    def get_settings(self) -> dict:
        with self._lock:
            if self.controller is None:
                return operator_settings(self.config)
            settings = {**operator_settings(self.config), **self.controller.current_settings()}
            settings["mute"] = bool(getattr(self.hardware.audio, "muted", settings["mute"]))
            return settings

    def get_stock(self) -> Optional[dict]:
        with self._lock:
            stock = getattr(self.controller, "stock", None)
            if stock is None:
                return None
            remaining = stock.remaining()
            return {
                "ok": True,
                "stock": {food: remaining.get(food, stock.starting_stock) for food in FOODS},
                "starting_stock": stock.starting_stock,
                "total_rewards": stock.total_rewards,
            }

    def put_settings(self, payload) -> dict:
        with self._lock:
            current = dict(self.config)
            if self.hardware is not None:
                current["mute"] = bool(getattr(self.hardware.audio, "muted", current.get("mute", False)))
            settings = normalize_settings(payload, current)
            if self.controller is None:
                raise RuntimeError("machine is not running")
            applied = {**settings, **self.controller.apply_settings(settings)}
            stored = load_config(self.config_path)
            stored.update(applied)
            save_config(stored, self.config_path)
            self.config.update(applied)
            return applied

    def poll_inputs(self) -> None:
        with self._lock:
            self._poll_keys()
            if self.controller is None:
                return
            if self.force_grid_value is not None and self.controller.state in ("idle", "stopped"):
                self.controller.force_next_grid(self.force_grid_value)
            self.controller.tick()

    def _poll_keys(self) -> None:
        if self.hardware.keys is not None and self.hardware.keys.poll():
            self.request_stop()

    def run_forever(self) -> None:
        self.start()
        mode = "mock" if self.mock else "pi"
        print(
            f"CrowFeed running ({mode}). "
            + (self.hardware.keys.HELP if self.hardware.keys else "Waiting for the arcade button."),
            flush=True,
        )
        if self.hardware.audio.muted:
            print("Sound off.", flush=True)
        try:
            while not self._stop.is_set():
                self.poll_inputs()
                time.sleep(0.01)
        except KeyboardInterrupt:
            self.request_stop()
        finally:
            self.close()

    def close(self) -> None:
        self._stop.set()
        if self._http_server is not None:
            try:
                self._http_server.shutdown()
            except Exception:
                pass
            self._http_server = None
        if self._http_thread is not None:
            self._http_thread.join(timeout=3.0)
            self._http_thread = None
        if self.flask_app is not None:
            try:
                shutdown_app(self.flask_app)
            except Exception:
                pass
            self.flask_app = None
        if self.stats is not None:
            try:
                self.stats.close()
            except Exception:
                pass
            self.stats = None
        if self.controller is not None:
            try:
                self.controller.close()
            except Exception:
                pass
            self.controller = None
        elif self.hardware is not None:
            for name in ("display", "audio", "button", "servo"):
                closer = getattr(getattr(self.hardware, name, None), "close", None)
                if callable(closer):
                    try:
                        closer()
                    except Exception:
                        pass
        if self.store is not None:
            try:
                self.store.close()
            except Exception:
                pass
            self.store = None
        if self.hardware is not None and not self.enable_flask:
            cameras = getattr(self.hardware, "cameras", None) or [self.hardware.camera]
            for camera in cameras:
                closer = getattr(camera, "close", None)
                if callable(closer):
                    try:
                        closer()
                    except Exception:
                        pass
            closer = getattr(self.hardware.mic, "close", None)
            if callable(closer):
                try:
                    closer()
                except Exception:
                    pass
        self._started = False


def main(argv: Optional[list[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    config = apply_cli_overrides(load_config(args.config), args)
    forced = parse_force_grid(args.force_grid) if args.force_grid else None
    app = CrowFeedApp(
        config,
        mock=wants_mocks(config),
        force_grid_value=forced,
        enable_flask=not args.no_flask,
        headless=True if args.headless else None,
        config_path=args.config,
    )

    def _handle_signal(_signum, _frame):
        app.request_stop()

    signal.signal(signal.SIGINT, _handle_signal)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, _handle_signal)
    app.run_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
