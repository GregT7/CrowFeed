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
    DEFAULT_DB_PATH,
    REPO_ROOT,
    load_config,
    match_mode,
    normalize_settings,
    operator_settings,
)
from hardware import create_hardware, wants_mocks
from live_view.server import create_app, shutdown_app
from network.status import network_status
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
        "--db",
        default=None,
        help=f"SQLite database for settings and logs. Default: {DEFAULT_DB_PATH}",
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
    return DEFAULT_DB_PATH


def resume_path(config: dict) -> Path:
    """Where game state waits while the game restarts."""
    return _db_path(config, _log_path(config)).parent / "resume_state.json"


def save_resume_state(state: dict, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = path.with_suffix(path.suffix + ".tmp")
    tmp_path.write_text(json.dumps(state, indent=2) + "\n", encoding="utf-8")
    tmp_path.replace(path)


def take_resume_state(path: Path) -> Optional[dict]:
    """Read and delete saved game state, so it is used at most once."""
    try:
        state = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        state = None
    try:
        path.unlink(missing_ok=True)
    except OSError:
        pass
    return state if isinstance(state, dict) else None


def _bind_server(host: str, port: int, app, attempts: int = 10):
    from live_view.server import make_live_server

    for attempt in range(attempts):
        try:
            return make_live_server(host, port, app)
        except (OSError, SystemExit):
            # werkzeug exits on a bind error; give a just-released port a moment.
            if attempt == attempts - 1:
                raise
            time.sleep(0.3)


class CrowFeedApp:
    """Owns the devices, the round controller, and the optional live view server."""

    def __init__(
        self,
        config: dict,
        mock: bool,
        force_grid_value=None,
        enable_flask: bool = True,
        headless: Optional[bool] = None,
        resume_from=None,
    ):
        self.config = dict(config)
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
        self.resume_from = Path(resume_from) if resume_from is not None else None
        self.restart_requested = False
        self.restart_delay_s = 0.25
        self.health_testing = False
        self.read_network = network_status
        self.network_interval_s = 15.0
        self._network: Optional[dict] = None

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
        self.stats = StatsSampler(
            self.store,
            interval_s=float(self.config.get("stats_interval_s", 5)),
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
        self.controller.should_stop = self._stop.is_set
        threading.Thread(target=self._watch_network, name="crowfeed-network", daemon=True).start()
        if self.force_grid_value is not None:
            self.controller.force_next_grid(self.force_grid_value)
        resumed = False
        if self.resume_from is not None:
            saved = take_resume_state(self.resume_from)
            if saved is not None:
                try:
                    self.controller.restore(saved)
                    resumed = True
                except (TypeError, ValueError, AttributeError) as exc:
                    print(f"Could not restore game state: {exc}", flush=True)
        if self.enable_flask:
            self._start_flask()
        self._started = True
        with self._lock:
            if resumed:
                self.controller.resume_session()
            else:
                self.controller.start_session()
            if self.log is not None:
                extra = {
                    "mock": self.mock,
                    "rolls_left": self.controller.rolls_left,
                    "settings": self._settings_snapshot(),
                }
                if resumed:
                    extra["resumed"] = True
                self.log.write("session_start", extra=extra)

    def _start_flask(self) -> None:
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
            put_stock=self.put_stock,
            request_restart=self.request_restart,
            feed_now=self.feed_now,
            run_health_test=self.run_health_test,
        )
        host = str(self.config.get("flask_host", "0.0.0.0"))
        port = int(self.config.get("flask_port", 5000))
        attempts = 10 if self.resume_from is not None else 1
        self._http_server = _bind_server(host, port, self.flask_app, attempts)
        self._http_thread = threading.Thread(
            target=self._http_server.serve_forever,
            name="crowfeed-flask",
            daemon=True,
        )
        self._http_thread.start()
        print(f"CrowFeed live view: http://127.0.0.1:{port}/", flush=True)

    def request_stop(self, *_args) -> None:
        self.restart_requested = False
        self._stop.set()
        display = getattr(self.hardware, "display", None) if self.hardware is not None else None
        closer = getattr(display, "close", None)
        if callable(closer):
            try:
                closer()
            except Exception:
                pass

    def request_restart(self) -> None:
        """Ask run_forever() to save the game and close so main() can reopen it."""
        if self._stop.is_set() or self.restart_requested:
            return
        self.restart_requested = True
        timer = threading.Timer(self.restart_delay_s, self._stop.set)
        timer.daemon = True
        timer.start()

    def _settings_snapshot(self) -> dict:
        """Operator settings, including the live controller values."""
        settings = operator_settings(self.config)
        if self.controller is not None:
            settings.update(self.controller.current_settings())
        if self.hardware is not None:
            settings["mute"] = bool(getattr(self.hardware.audio, "muted", settings["mute"]))
        settings["mode"] = match_mode(settings)
        return settings

    def get_settings(self) -> dict:
        with self._lock:
            if self.controller is None:
                return operator_settings(self.config)
            return self._settings_snapshot()

    def get_stock(self) -> Optional[dict]:
        with self._lock:
            stock = getattr(self.controller, "stock", None)
            if stock is None:
                return None
            remaining = stock.remaining()
            return {
                "ok": True,
                "stock": {food: remaining.get(food, stock.starting_stock) for food in FOODS},
                "loaded": stock.loaded(),
                "starting_stock": stock.starting_stock,
                "total_rewards": stock.total_rewards,
            }

    def put_stock(self, payload) -> dict:
        with self._lock:
            stock = getattr(self.controller, "stock", None)
            if stock is None:
                raise RuntimeError("stock is not available")
            raw = payload.get("stock") if isinstance(payload, dict) else None
            if not isinstance(raw, dict):
                raise ValueError("stock must be an object")
            remaining = stock.remaining()
            for food, count in raw.items():
                if food not in remaining:
                    raise ValueError(f"unknown food: {food}")
                if isinstance(count, bool) or not isinstance(count, (int, float)) or count != int(count) or int(count) < 0:
                    raise ValueError(f"{food} must be a whole number")
                stock.set_remaining(food, int(count))
            remaining = stock.remaining()
            return {
                "ok": True,
                "stock": {food: remaining.get(food, stock.starting_stock) for food in FOODS},
                "loaded": stock.loaded(),
                "starting_stock": stock.starting_stock,
                "total_rewards": stock.total_rewards,
            }

    def run_health_test(self, part) -> dict:
        from live_view.health_tests import run_part_test

        with self._lock:
            hardware = self.hardware
            hub = None
            if self.flask_app is not None:
                hub = self.flask_app.config.get("CROWFEED_HUB")
            display = getattr(hardware, "display", None) if hardware is not None else None
            audio = getattr(hardware, "audio", None) if hardware is not None else None

            def restore() -> None:
                if self.controller is not None:
                    self.controller._show_resting()

            self.health_testing = True
            try:
                return run_part_test(
                    part,
                    hub,
                    hardware,
                    display=display,
                    audio=audio,
                    restore=restore,
                    mock=self.mock,
                )
            finally:
                self.health_testing = False

    def feed_now(self, food) -> dict:
        with self._lock:
            if self.controller is None:
                raise RuntimeError("machine is not running")
            if isinstance(food, dict):
                return self.controller.feed_now(food)
            name = str(food or "peanuts")
            return self.controller.feed_now(name)

    def put_settings(self, payload) -> dict:
        with self._lock:
            current = dict(self.config)
            if self.hardware is not None:
                current["mute"] = bool(getattr(self.hardware.audio, "muted", current.get("mute", False)))
            settings = normalize_settings(payload, current)
            if self.controller is None:
                raise RuntimeError("machine is not running")
            applied = {**settings, **self.controller.apply_settings(settings)}
            self.store.write_settings(applied)
            self.config.update(applied)
            if self.log is not None:
                snapshot = self._settings_snapshot()
                snapshot.update(applied)
                self.log.write("settings_save", extra={"settings": snapshot})
            return applied

    def poll_inputs(self) -> None:
        with self._lock:
            self._poll_keys()
            if self.controller is None:
                return
            if self.health_testing:
                return
            if self.force_grid_value is not None and self.controller.state in ("idle", "stopped"):
                self.controller.force_next_grid(self.force_grid_value)
            self.controller.tick()

    def _watch_network(self) -> None:
        """Read the network off the game loop, since the lookup can be slow."""
        while not self._stop.is_set():
            try:
                self._network = self.read_network()
            except Exception as exc:
                print(f"Could not read network status: {exc}", flush=True)
            self._stop.wait(self.network_interval_s)

    def _poll_keys(self) -> None:
        network, self._network = self._network, None
        show = getattr(self.hardware.display, "set_network", None)
        if network is not None and show is not None:
            show(network.get("wifi", ""), network.get("ip", ""))
        if self.hardware.keys is not None and self.hardware.keys.poll():
            self.request_stop()
        flush = getattr(self.hardware.display, "flush_present", None)
        if callable(flush):
            flush()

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
            if self.restart_requested and self.controller is not None:
                with self._lock:
                    try:
                        save_resume_state(self.controller.snapshot(), resume_path(self.config))
                    except OSError as exc:
                        print(f"Could not save game state: {exc}", flush=True)
            self.close()

    def close(self) -> None:
        self._stop.set()
        if self._http_server is not None:
            try:
                self._http_server.shutdown()
            except Exception:
                pass
            try:
                self._http_server.server_close()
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
    forced = parse_force_grid(args.force_grid) if args.force_grid else None

    db_path = Path(args.db).resolve() if args.db else DEFAULT_DB_PATH

    def build(resume_from=None) -> CrowFeedApp:
        config = apply_cli_overrides(load_config(db_path if args.db else None), args)
        # Settings and logs always share the database the settings came from.
        config["db_path"] = str(db_path)
        return CrowFeedApp(
            config,
            mock=wants_mocks(config),
            force_grid_value=forced,
            enable_flask=not args.no_flask,
            headless=True if args.headless else None,
            resume_from=resume_from,
        )

    app = build()
    quitting = threading.Event()

    def _handle_signal(_signum, _frame):
        quitting.set()
        app.request_stop()

    signal.signal(signal.SIGINT, _handle_signal)
    if hasattr(signal, "SIGTERM"):
        signal.signal(signal.SIGTERM, _handle_signal)
    while not quitting.is_set():
        app.run_forever()
        if not app.restart_requested or quitting.is_set():
            break
        print("CrowFeed restarting...", flush=True)
        app = build(resume_path(app.config))
    return 0


if __name__ == "__main__":
    sys.exit(main())
