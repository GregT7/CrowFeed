"""Live view web page: MJPEG camera plus synchronized mic audio, served by Flask."""

from __future__ import annotations

import json
import struct
import threading
import time
from pathlib import Path
from typing import Optional

from flask import Flask, Response, jsonify, render_template, request, send_file

from config import REPO_ROOT
from live_view.combine import Combiner
from live_view.logs import query_events, resolve_log_path, write_health_events
from live_view.parts import check_parts
from live_view.recorder import Recorder, RecordingError
from live_view.speaker_mix import LiveMix, cue_record

PACKAGE_DIR = Path(__file__).resolve().parent
DEFAULT_RECORDINGS_DIR = REPO_ROOT / "recordings"

AUDIO_MAGIC = b"CFAD"
MJPEG_BOUNDARY = "crowfeedframe"
DISPLAY_ID = "display"
DISPLAY_NAME = "Game Display"


def camera_id_of(camera, index: int = 0) -> str:
    raw = getattr(camera, "id", None) or getattr(camera, "camera_id", None)
    if raw:
        return str(raw)
    return "csi" if index == 0 else f"camera{index}"


def camera_name_of(camera, camera_id: str) -> str:
    raw = getattr(camera, "name", None)
    return str(raw) if raw else camera_id


def normalize_cameras(camera=None, cameras=None) -> list:
    """Accept the old single camera or a list of camera sources."""
    if cameras is None:
        if camera is None:
            raise ValueError("create_app needs a camera or cameras")
        sources = [camera]
    else:
        sources = list(cameras)
        if not sources and camera is not None:
            sources = [camera]
    if not sources:
        raise ValueError("create_app needs at least one camera")
    seen = set()
    for index, source in enumerate(sources):
        camera_id = camera_id_of(source, index)
        if camera_id in seen:
            camera_id = f"{camera_id}-{index}"
        seen.add(camera_id)
        source.id = camera_id
        source.name = camera_name_of(source, camera_id)
    return sources


class LiveHub:
    """Fan-out latest camera frames and mic chunks to HTTP clients."""

    def __init__(self, camera, mic, cameras=None):
        sources = normalize_cameras(camera=camera, cameras=cameras)
        self.cameras = {source.id: source for source in sources}
        self.camera_order = [source.id for source in sources]
        self.default_camera_id = self.camera_order[0]
        self.camera = self.cameras[self.default_camera_id]
        self.mic = mic
        self.sample_rate = int(getattr(mic, "sample_rate", 16000))
        self.channels = int(getattr(mic, "channels", 1))
        self.sample_width = int(getattr(mic, "sample_width", 2))
        self.speaker = LiveMix(self.sample_rate)
        self._lock = threading.Lock()
        self._frame_ready = threading.Condition(self._lock)
        self._audio_ready = threading.Condition(self._lock)
        self._frames = {
            camera_id: {"jpeg": b"", "ts": 0.0, "frame_id": 0} for camera_id in self.camera_order
        }
        self._latest_audio = b""
        self._latest_mic = b""
        self._latest_game = b""
        self._latest_audio_ts = 0.0
        self._audio_id = 0
        self._audio_seq = 0
        self._stop = threading.Event()
        self._threads = []
        self._started = False
        self._frame_listeners = []
        self._camera_listeners = []
        self._audio_listeners = []
        self._has_display = False
        self._display_viewers = 0

    def list_cameras(self) -> list[dict]:
        views = [
            {"id": camera_id, "name": camera_name_of(self.cameras[camera_id], camera_id)}
            for camera_id in self.camera_order
        ]
        if self._has_display:
            views.append({"id": DISPLAY_ID, "name": DISPLAY_NAME})
        return views

    def has_camera(self, camera_id: str) -> bool:
        return camera_id in self.cameras or self.is_display(camera_id)

    def enable_display(self) -> None:
        """Add the game display as a view fed by publish_display()."""
        if DISPLAY_ID in self.cameras:
            return
        with self._lock:
            self._frames[DISPLAY_ID] = {"jpeg": b"", "ts": 0.0, "frame_id": 0}
            self._has_display = True

    def is_display(self, camera_id: str) -> bool:
        return self._has_display and camera_id == DISPLAY_ID

    def watch_display(self) -> int:
        """Count a display viewer and return the frame id to wait after."""
        with self._lock:
            self._display_viewers += 1
            if self._display_viewers == 1:
                return self._frames[DISPLAY_ID]["frame_id"]
            return 0

    def unwatch_display(self) -> None:
        with self._lock:
            self._display_viewers = max(self._display_viewers - 1, 0)

    def display_watched(self) -> bool:
        with self._lock:
            return self._display_viewers > 0

    def publish_display(self, jpeg: bytes, timestamp: float) -> None:
        if not self._has_display or not jpeg:
            return
        with self._frame_ready:
            latest = self._frames[DISPLAY_ID]
            latest["jpeg"] = jpeg
            latest["ts"] = timestamp
            latest["frame_id"] += 1
            self._frame_ready.notify_all()

    def start(self) -> None:
        if self._started:
            return
        self._started = True
        threads = []
        for camera_id in self.camera_order:
            video_thread = threading.Thread(
                target=self._pump_video,
                args=(camera_id,),
                name=f"crowfeed-video-{camera_id}",
                daemon=True,
            )
            threads.append(video_thread)
        audio_thread = threading.Thread(target=self._pump_audio, name="crowfeed-audio", daemon=True)
        threads.append(audio_thread)
        self._threads = threads
        for thread in threads:
            thread.start()

    def close(self) -> None:
        self._stop.set()
        for camera in self.cameras.values():
            try:
                camera.close()
            except Exception:
                pass
        try:
            self.mic.close()
        except Exception:
            pass
        with self._lock:
            self._frame_ready.notify_all()
            self._audio_ready.notify_all()

    def snapshot(self) -> dict:
        with self._lock:
            latest = self._frames[self.default_camera_id]
            return {
                "ok": True,
                "server_time": time.time(),
                "video_ts": latest["ts"],
                "audio_ts": self._latest_audio_ts,
                "sample_rate": self.sample_rate,
                "channels": self.channels,
            }

    def wait_frame(self, last_id: int, timeout: float = 1.0, camera_id: Optional[str] = None):
        camera_id = camera_id or self.default_camera_id
        deadline = time.time() + timeout
        with self._frame_ready:
            while not self._stop.is_set() and self._frames[camera_id]["frame_id"] == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._frame_ready.wait(remaining)
            latest = self._frames[camera_id]
            return latest["jpeg"], latest["ts"], latest["frame_id"]

    def wait_audio(self, last_id: int, timeout: float = 1.0, source: str = "both"):
        deadline = time.time() + timeout
        with self._audio_ready:
            while not self._stop.is_set() and self._audio_id == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._audio_ready.wait(remaining)
            source = str(source or "both").strip().lower()
            if source == "mic":
                chunk = self._latest_mic
            elif source in {"game", "speaker"}:
                chunk = self._latest_game
            else:
                chunk = self._latest_audio
            return chunk, self._latest_audio_ts, self._audio_id, self._audio_seq

    def stopped(self) -> bool:
        return self._stop.is_set()

    def add_frame_listener(self, callback) -> None:
        with self._lock:
            self._frame_listeners.append(callback)

    def remove_frame_listener(self, callback) -> None:
        with self._lock:
            if callback in self._frame_listeners:
                self._frame_listeners.remove(callback)

    def add_camera_listener(self, callback) -> None:
        """Call callback(camera_id, jpeg, timestamp) for every non-default camera."""
        with self._lock:
            self._camera_listeners.append(callback)

    def remove_camera_listener(self, callback) -> None:
        with self._lock:
            if callback in self._camera_listeners:
                self._camera_listeners.remove(callback)

    def add_audio_listener(self, callback) -> None:
        with self._lock:
            self._audio_listeners.append(callback)

    def remove_audio_listener(self, callback) -> None:
        with self._lock:
            if callback in self._audio_listeners:
                self._audio_listeners.remove(callback)

    def latest_jpeg(self, camera_id: Optional[str] = None) -> bytes:
        with self._lock:
            return self._frames[camera_id or self.default_camera_id]["jpeg"]

    def _pump_video(self, camera_id: str) -> None:
        camera = self.cameras[camera_id]
        try:
            for jpeg in camera.frames():
                if self._stop.is_set():
                    break
                if not jpeg:
                    continue
                timestamp = float(getattr(camera, "last_timestamp", 0.0) or time.time())
                with self._frame_ready:
                    latest = self._frames[camera_id]
                    latest["jpeg"] = jpeg
                    latest["ts"] = timestamp
                    latest["frame_id"] += 1
                    listeners = (
                        list(self._frame_listeners)
                        if camera_id == self.default_camera_id
                        else []
                    )
                    camera_listeners = (
                        [] if camera_id == self.default_camera_id else list(self._camera_listeners)
                    )
                    self._frame_ready.notify_all()
                for callback in listeners:
                    try:
                        callback(jpeg, timestamp)
                    except Exception:
                        pass
                for callback in camera_listeners:
                    try:
                        callback(camera_id, jpeg, timestamp)
                    except Exception:
                        pass
        except Exception:
            if not self._stop.is_set():
                self._stop.set()

    def _pump_audio(self) -> None:
        try:
            for chunk in self.mic.chunks():
                if self._stop.is_set():
                    break
                if not chunk:
                    continue
                mic_chunk = chunk
                game_chunk = b""
                if self.channels == 1 and self.sample_width == 2:
                    samples = len(chunk) // 2
                    game_chunk = self.speaker.take(samples)
                    chunk = _mix_pcm(mic_chunk, game_chunk)
                timestamp = float(getattr(self.mic, "last_timestamp", 0.0) or time.time())
                with self._audio_ready:
                    self._latest_mic = mic_chunk
                    self._latest_game = game_chunk or mic_chunk
                    self._latest_audio = chunk
                    self._latest_audio_ts = timestamp
                    self._audio_id += 1
                    self._audio_seq += 1
                    listeners = list(self._audio_listeners)
                    self._audio_ready.notify_all()
                for callback in listeners:
                    try:
                        callback(chunk, timestamp)
                    except Exception:
                        pass
        except Exception:
            if not self._stop.is_set():
                self._stop.set()


def _mix_pcm(mic: bytes, game: bytes) -> bytes:
    import numpy as np

    left = np.frombuffer(mic, dtype="<i2").astype(np.int32)
    right = np.frombuffer(game, dtype="<i2").astype(np.int32)
    if right.size < left.size:
        right = np.pad(right, (0, left.size - right.size))
    mixed = np.clip(left + right[: left.size], -32768, 32767).astype("<i2")
    return mixed.tobytes()


def pack_audio_frame(seq: int, timestamp: float, payload: bytes) -> bytes:
    header = struct.pack("<4sIdI", AUDIO_MAGIC, int(seq) & 0xFFFFFFFF, float(timestamp), len(payload))
    return header + payload


def make_live_server(host: str, port: int, app):
    """Bind a threaded live-view server without a reverse-DNS lookup.

    Werkzeug's make_server sets the server name with socket.getfqdn, which can
    stall for about 35 seconds on macOS when that lookup times out.
    """
    import socketserver

    from werkzeug.serving import ThreadedWSGIServer, WSGIRequestHandler

    class LiveServer(ThreadedWSGIServer):
        def server_bind(self):
            socketserver.TCPServer.server_bind(self)
            bind_host, bind_port = self.server_address[:2]
            self.server_name = str(bind_host)
            self.server_port = bind_port

    return LiveServer(host, int(port), app, WSGIRequestHandler)


def create_app(
    camera=None,
    mic=None,
    cameras=None,
    recordings_dir=None,
    log_path=None,
    store=None,
    hardware=None,
    display=None,
    audio=None,
    get_settings=None,
    put_settings=None,
    mock=None,
    get_stock=None,
    put_stock=None,
    request_restart=None,
    feed_now=None,
    run_health_test=None,
) -> Flask:
    """Serve these cameras and mic. shutdown_app() closes them."""
    hub = LiveHub(camera, mic, cameras=cameras)
    hub.start()
    source = hub.camera
    recorder = Recorder(
        Path(recordings_dir) if recordings_dir is not None else DEFAULT_RECORDINGS_DIR,
        log_path=Path(log_path) if log_path is not None else None,
        sample_rate=hub.sample_rate,
        channels=hub.channels,
        sample_width=hub.sample_width,
        fps=float(getattr(source, "fps", 20.0) or 20.0),
        width=int(getattr(source, "width", 640) or 640),
        height=int(getattr(source, "height", 480) or 480),
    )
    recorder.capture_screen = callable(getattr(display, "snapshot_jpeg", None))
    recorder.capture_speaker = callable(getattr(audio, "add_play_listener", None))
    if recorder.capture_screen:
        recorder.screen_width = int(getattr(display, "width", 1024) or 1024)
        recorder.screen_height = int(getattr(display, "height", 600) or 600)
        hub.enable_display()
    hub.add_frame_listener(recorder.add_frame)
    extra_cameras = [camera_id for camera_id in hub.camera_order if camera_id != hub.default_camera_id]
    for camera_id in extra_cameras:
        extra = hub.cameras[camera_id]
        recorder.add_camera(camera_id, camera_name_of(extra, camera_id), float(getattr(extra, "fps", 0.0) or 0.0))
    hub.add_camera_listener(recorder.add_camera_frame)
    hub.add_audio_listener(recorder.add_audio)

    capture_stop = threading.Event()
    screen_thread = None

    def on_speaker_play(cue, path, timestamp) -> None:
        try:
            hub.speaker.add_wav(path)
        except Exception:
            pass
        if not recorder.recording():
            return
        try:
            recorder.add_speaker_cue(cue_record(cue, path, timestamp))
        except Exception:
            pass

    if recorder.capture_speaker:
        audio.add_play_listener(on_speaker_play)

    def grab_screen(record: bool = True) -> None:
        if not recorder.capture_screen:
            return
        recording = recorder.recording()
        if not recording and not hub.display_watched():
            return
        try:
            jpeg = display.snapshot_jpeg()
        except Exception:
            jpeg = b""
        if jpeg:
            timestamp = time.time()
            hub.publish_display(jpeg, timestamp)
            if recording and record:
                recorder.add_screen_frame(jpeg, timestamp)

    def pump_screen() -> None:
        record_every = 1.0 / max(float(recorder.fps), 1.0)
        next_record = 0.0
        while not capture_stop.is_set() and not hub.stopped():
            started = time.time()
            # Live viewers get a smoother stream; recordings keep their own rate.
            interval = min(record_every, 1.0 / 24.0) if hub.display_watched() else record_every
            record = interval == record_every or started >= next_record
            if record:
                next_record = max(next_record + record_every, started)
            try:
                grab_screen(record)
            except Exception:
                pass
            remaining = interval - (time.time() - started)
            if remaining > 0:
                capture_stop.wait(remaining)

    if recorder.capture_screen:
        screen_thread = threading.Thread(target=pump_screen, name="crowfeed-screen", daemon=True)
        screen_thread.start()
    log_stop = threading.Event()

    app = Flask(
        __name__,
        template_folder=str(PACKAGE_DIR / "templates"),
        static_folder=str(PACKAGE_DIR / "static"),
    )
    app.config["CROWFEED_HUB"] = hub
    app.config["CROWFEED_RECORDER"] = recorder
    combiner = Combiner(recorder)
    recorder.is_busy = combiner.busy
    app.config["CROWFEED_COMBINER"] = combiner
    app.config["CROWFEED_STORE"] = store
    app.config["CROWFEED_HARDWARE"] = hardware
    app.config["CROWFEED_AUDIO"] = audio
    app.config["CROWFEED_SPEAKER_TAP"] = on_speaker_play
    app.config["CROWFEED_CAPTURE_STOP"] = capture_stop
    app.config["CROWFEED_SCREEN_THREAD"] = screen_thread
    app.config["CROWFEED_GRAB_SCREEN"] = grab_screen
    app.config["CROWFEED_LOG_STOP"] = log_stop
    app.config["CROWFEED_LOG_PATH"] = resolve_log_path(log_path) if log_path else None
    from network.routes import register_network_routes

    register_network_routes(app, mock=mock)

    @app.route("/")
    def index():
        return render_template("live.html")

    @app.route("/health")
    def health():
        return jsonify({"ok": True, "status": "ok"})

    @app.route("/health/parts")
    def health_parts():
        report = check_parts(hub, app.config.get("CROWFEED_HARDWARE"))
        path = app.config.get("CROWFEED_LOG_PATH")
        store = app.config.get("CROWFEED_STORE")
        parts = report.get("parts") or []
        if path is not None:
            written = write_health_events(path, parts)
            if store is not None:
                for event in written:
                    stored = dict(event)
                    stored["extras"] = {
                        "part": event.get("part"),
                        "ok": event.get("ok"),
                        "detail": event.get("detail"),
                    }
                    store.insert_event(stored)
        else:
            for item in parts:
                mark = "ok" if item.get("ok") else "FAIL"
                print(
                    f"health {item.get('name')}: {mark} {item.get('detail') or ''}".rstrip(),
                    flush=True,
                )
        return jsonify(report)

    @app.route("/health/test", methods=["POST"])
    def health_test():
        payload = request.get_json(silent=True) or {}
        part = payload.get("part") if isinstance(payload, dict) else None
        runner = run_health_test
        try:
            if runner is None:
                from live_view.health_tests import run_part_test

                result = run_part_test(
                    part,
                    hub,
                    app.config.get("CROWFEED_HARDWARE"),
                    display=display,
                    audio=audio,
                )
            else:
                result = runner(part)
        except ValueError as exc:
            return jsonify({"ok": False, "error": str(exc)}), 400
        except Exception as exc:
            return jsonify({"ok": False, "error": str(exc)}), 500
        status = 200 if result.get("ok") or result.get("warn") else 409
        return jsonify(result), status

    @app.route("/sync")
    def sync():
        return jsonify(hub.snapshot())

    @app.route("/cameras")
    def cameras():
        return jsonify(
            {
                "ok": True,
                "cameras": hub.list_cameras(),
                "main": hub.default_camera_id,
            }
        )

    restarting = threading.Event()

    @app.route("/restart", methods=["POST"])
    def restart():
        if request_restart is None:
            return jsonify({"ok": False, "error": "restart is not available"}), 503
        response = jsonify({"ok": True, "status": "restarting"})
        if not restarting.is_set():
            restarting.set()
            # Runs once the response has been written to the client.
            response.call_on_close(request_restart)
        return response

    @app.route("/settings", methods=["GET", "PUT", "POST"])
    def settings():
        if restarting.is_set():
            return jsonify({"ok": False, "error": "the game is restarting"}), 503
        if request.method == "GET":
            if get_settings is None:
                return jsonify({"ok": False, "error": "settings are not available"}), 503
            return jsonify(get_settings())
        if put_settings is None:
            return jsonify({"ok": False, "error": "settings are not available"}), 503
        payload = request.get_json(silent=True)
        try:
            saved = put_settings(payload)
        except ValueError as exc:
            return jsonify({"ok": False, "error": str(exc)}), 400
        except Exception as exc:
            return jsonify({"ok": False, "error": str(exc)}), 500
        return jsonify(saved)

    @app.route("/feed", methods=["POST"])
    def feed():
        if restarting.is_set():
            return jsonify({"ok": False, "error": "the game is restarting"}), 503
        if feed_now is None:
            return jsonify({"ok": False, "error": "feed is not available"}), 503
        payload = request.get_json(silent=True) or {}
        body = payload if isinstance(payload, dict) else {"food": "peanuts"}
        try:
            saved = feed_now(body if (body.get("foods") or body.get("drops") or body.get("count")) else body.get("food", "peanuts"))
        except ValueError as exc:
            return jsonify({"ok": False, "error": str(exc)}), 400
        except Exception as exc:
            return jsonify({"ok": False, "error": str(exc)}), 500
        if saved.get("busy"):
            return jsonify(saved), 409
        status = 200 if saved.get("ok", True) or saved.get("empty") else 409
        return jsonify(saved), status

    @app.route("/stock", methods=["GET", "PUT"])
    def stock():
        if request.method == "PUT":
            if put_stock is None:
                return jsonify({"ok": False, "error": "stock is not available"}), 503
            payload = request.get_json(silent=True)
            try:
                saved = put_stock(payload)
            except ValueError as exc:
                return jsonify({"ok": False, "error": str(exc)}), 400
            except Exception as exc:
                return jsonify({"ok": False, "error": str(exc)}), 500
            return jsonify(saved)
        payload = get_stock() if get_stock is not None else None
        if payload is None:
            return jsonify({"ok": False, "error": "stock is not available"}), 503
        return jsonify({"ok": True, **payload})

    @app.route("/video")
    def video():
        camera_id = (request.args.get("camera") or hub.default_camera_id).strip()
        if not hub.has_camera(camera_id):
            return jsonify({"ok": False, "error": "unknown camera", "camera": camera_id}), 404
        is_display = hub.is_display(camera_id)

        def generate():
            if not is_display:
                yield from frames(0)
                return
            last_id = hub.watch_display()
            try:
                yield from frames(last_id)
            finally:
                hub.unwatch_display()

        def frames(last_id: int):
            while not hub.stopped():
                jpeg, timestamp, frame_id = hub.wait_frame(
                    last_id, timeout=1.0, camera_id=camera_id
                )
                if not jpeg:
                    continue
                if frame_id == last_id:
                    # Resend the display frame so clients do not time out.
                    if not is_display or hub.stopped():
                        continue
                    timestamp = time.time()
                last_id = frame_id
                header = (
                    f"--{MJPEG_BOUNDARY}\r\n"
                    "Content-Type: image/jpeg\r\n"
                    f"Content-Length: {len(jpeg)}\r\n"
                    f"X-Timestamp: {timestamp:.6f}\r\n"
                    "\r\n"
                ).encode("ascii")
                yield header + jpeg + b"\r\n"

        return Response(
            generate(),
            mimetype=f"multipart/x-mixed-replace; boundary={MJPEG_BOUNDARY}",
            headers={"Cache-Control": "no-cache, no-store, must-revalidate", "Pragma": "no-cache"},
        )

    def _parse_log_query():
        event_type = (request.args.get("event_type") or request.args.get("type") or "").strip() or None
        text = (request.args.get("text") or request.args.get("q") or "").strip() or None
        since = (request.args.get("since") or "").strip() or None
        until = (request.args.get("until") or "").strip() or None
        part = (request.args.get("part") or "").strip() or None
        limit_raw = request.args.get("limit")
        limit = None
        if limit_raw not in (None, ""):
            try:
                limit = int(limit_raw)
            except ValueError:
                return None, (jsonify({"ok": False, "error": "limit must be an integer"}), 400)
        return (event_type, text, since, limit, part, until), None

    def _current_stats():
        from store.stats import read_stats

        store = app.config.get("CROWFEED_STORE")
        live = read_stats()
        if not live.get("is_pi"):
            # Off a Pi there is nothing to report, and a fixed stamp keeps the stream quiet.
            return {**live, "timestamp": None}
        sample = store.latest_stats() if store is not None else None
        if sample is None:
            return read_stats(network=True)
        return {**live, **sample}

    def _log_snapshot(event_type, text, since, limit, part=None, until=None):
        store = app.config.get("CROWFEED_STORE")
        events = []
        if store is not None:
            events = store.query_events(
                event_type=event_type,
                text=text,
                since=since,
                until=until,
                limit=limit,
                part=part,
            )
        elif app.config.get("CROWFEED_LOG_PATH") is not None:
            events = query_events(
                app.config.get("CROWFEED_LOG_PATH"),
                part=part,
                limit=limit,
            )
        sample = _current_stats()
        return {
            "ok": True,
            "part": part or "",
            "events": events,
            "timestamp": sample.get("timestamp"),
            "temperature_c": sample.get("temperature_c"),
            "free_memory_bytes": sample.get("free_memory_bytes"),
            "hostname": sample.get("hostname"),
            "model": sample.get("model"),
            "is_pi": bool(sample.get("is_pi")),
            "wifi": sample.get("wifi"),
            "ip": sample.get("ip"),
        }

    def _session_snapshot():
        store = app.config.get("CROWFEED_STORE")

        def _events(event_type=None, since=None):
            if store is not None:
                return store.query_events(
                    event_type=event_type, since=since, limit=1000
                )
            if app.config.get("CROWFEED_LOG_PATH") is not None:
                events = query_events(
                    app.config.get("CROWFEED_LOG_PATH"), limit=1000
                )
                if event_type:
                    events = [
                        event
                        for event in events
                        if event.get("event_type") == event_type
                    ]
                if since:
                    events = [
                        event
                        for event in events
                        if str(event.get("timestamp") or "") >= str(since)
                    ]
                return events
            return []

        starts = _events("session_start")
        latest = starts[0] if starts else None
        started = (latest or {}).get("timestamp")
        foods = {"peanuts": 0, "blueberries": 0, "grapes": 0, "mealworms": 0}
        total = 0
        for event in _events("feed_now", since=started):
            extras = event.get("extras") if isinstance(event.get("extras"), dict) else {}
            food = event.get("food") or extras.get("food")
            dispensed = event.get("foods_dispensed") or []
            if not food and dispensed:
                food = dispensed[0]
            if event.get("empty") or extras.get("empty"):
                continue
            total += 1
            if food in foods:
                foods[food] += 1
        elapsed = 0.0
        if started:
            try:
                from datetime import datetime, timezone

                stamp = datetime.fromisoformat(str(started).replace("Z", "+00:00"))
                if stamp.tzinfo is None:
                    stamp = stamp.replace(tzinfo=timezone.utc)
                elapsed = max(0.0, (datetime.now(timezone.utc) - stamp).total_seconds())
            except ValueError:
                elapsed = 0.0
        return {
            "ok": True,
            "session_number": len(starts),
            "session_started": started,
            "session_seconds": elapsed,
            "feed_now_total": total,
            "feed_now_by_food": foods,
        }

    @app.route("/session")
    def session():
        return jsonify(_session_snapshot())

    @app.route("/logs")
    def logs():
        parsed, error = _parse_log_query()
        if error is not None:
            return error
        snapshot = _log_snapshot(*parsed)
        return jsonify({"ok": True, "part": snapshot["part"], "events": snapshot["events"]})

    @app.route("/logs/stats")
    def logs_stats():
        sample = _current_stats()
        return jsonify(
            {
                "ok": True,
                "timestamp": sample.get("timestamp"),
                "temperature_c": sample.get("temperature_c"),
                "free_memory_bytes": sample.get("free_memory_bytes"),
                "hostname": sample.get("hostname"),
                "model": sample.get("model"),
                "is_pi": bool(sample.get("is_pi")),
                "wifi": sample.get("wifi"),
                "ip": sample.get("ip"),
            }
        )

    @app.route("/logs/stream")
    def logs_stream():
        parsed, error = _parse_log_query()
        if error is not None:
            return error
        def generate():
            last = None
            while not log_stop.is_set() and not hub.stopped():
                payload = _log_snapshot(*parsed)
                encoded = json.dumps(payload, separators=(",", ":"), default=str)
                if encoded != last:
                    yield f"data: {encoded}\n\n"
                    last = encoded
                log_stop.wait(0.4)

        return Response(
            generate(),
            mimetype="text/event-stream",
            headers={
                "Cache-Control": "no-cache, no-store, must-revalidate",
                "X-Accel-Buffering": "no",
            },
        )

    @app.route("/audio")
    def audio():
        source = str(request.args.get("source") or "both")

        def generate():
            last_id = 0
            while not hub.stopped():
                chunk, timestamp, audio_id, seq = hub.wait_audio(last_id, timeout=1.0, source=source)
                if not chunk or audio_id == last_id:
                    continue
                last_id = audio_id
                yield pack_audio_frame(seq, timestamp, chunk)

        return Response(
            generate(),
            mimetype="application/octet-stream",
            headers={
                "Cache-Control": "no-cache, no-store, must-revalidate",
                "X-Audio-Magic": "CFAD",
                "X-Sample-Rate": str(hub.sample_rate),
                "X-Channels": str(hub.channels),
                "X-Sample-Width": str(hub.sample_width),
                "X-Encoding": "pcm_s16le",
            },
        )

    def _recording_error(exc: RecordingError):
        return jsonify({"ok": False, "error": str(exc)}), exc.status

    def _json_body() -> dict:
        payload = request.get_json(silent=True)
        return payload if isinstance(payload, dict) else {}

    @app.route("/recordings/start", methods=["POST"])
    def recordings_start():
        try:
            view = _json_body().get("default_view")
            result = recorder.start(view.strip() if isinstance(view, str) else "")
            latest = hub.latest_jpeg()
            if latest:
                recorder.add_frame(latest, time.time())
            for camera_id in extra_cameras:
                latest = hub.latest_jpeg(camera_id)
                if latest:
                    recorder.add_camera_frame(camera_id, latest, time.time())
            grab_screen()
            return jsonify(result)
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/stop", methods=["POST"])
    def recordings_stop():
        try:
            result = recorder.stop()
            combiner.after_recording(result["folder"])
            return jsonify(result)
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings")
    def recordings_list():
        return jsonify(recorder.list_recordings())

    @app.route("/recordings/delete", methods=["POST"])
    def recordings_delete_folder():
        body = _json_body()
        try:
            return jsonify(recorder.delete_folder(body.get("folder", "")))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/rename", methods=["POST"])
    def recordings_rename_folder():
        body = _json_body()
        try:
            return jsonify(recorder.rename_folder(body.get("folder", ""), body.get("name", "")))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/rename_file", methods=["POST"])
    def recordings_rename_file():
        body = _json_body()
        try:
            return jsonify(
                recorder.rename_file(body.get("folder", ""), body.get("file", ""), body.get("name", ""))
            )
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/<folder>/preview")
    def recordings_folder_preview(folder):
        try:
            path = recorder.preview_path(folder)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="image/jpeg", max_age=0)

    @app.route("/recordings/<folder>/files/<filename>/preview")
    def recordings_file_preview(folder, filename):
        try:
            path = recorder.preview_path(folder, filename)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="image/jpeg", max_age=0)

    @app.route("/recordings/<folder>/files/<filename>")
    def recordings_file(folder, filename):
        try:
            path = recorder.file_path(folder, filename)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, max_age=0, as_attachment=False, download_name=path.name)

    def _playback_file() -> Optional[str]:
        return (request.args.get("file") or "").strip() or None

    @app.route("/recordings/<folder>/playback")
    def recordings_playback(folder):
        try:
            return jsonify(recorder.playback_info(folder, _playback_file()))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/<folder>/playback/frame/<int:index>")
    def recordings_playback_frame(folder, index):
        try:
            jpeg = recorder.playback_frame(folder, index, _playback_file())
        except RecordingError as exc:
            return _recording_error(exc)
        return Response(jpeg, mimetype="image/jpeg", headers={"Cache-Control": "no-cache"})

    @app.route("/recordings/<folder>/playback/frames")
    def recordings_playback_frames(folder):
        try:
            path = recorder.playback_video_path(folder, _playback_file())
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="video/x-msvideo", max_age=0, as_attachment=False, download_name="frames.avi")

    @app.route("/recordings/<folder>/playback/video")
    def recordings_playback_video(folder):
        filename = _playback_file()
        try:
            info = recorder.playback_info(folder, filename)
        except RecordingError as exc:
            return _recording_error(exc)
        fps = max(float(info.get("fps") or 20.0), 1.0)
        frame_count = int(info.get("frame_count") or 0)

        def generate():
            for index in range(frame_count):
                try:
                    jpeg = recorder.playback_frame(folder, index, filename)
                except RecordingError:
                    break
                header = (
                    f"--{MJPEG_BOUNDARY}\r\n"
                    "Content-Type: image/jpeg\r\n"
                    f"Content-Length: {len(jpeg)}\r\n"
                    f"X-Frame: {index}\r\n"
                    "\r\n"
                ).encode("ascii")
                yield header + jpeg + b"\r\n"
                time.sleep(1.0 / fps)

        return Response(
            generate(),
            mimetype=f"multipart/x-mixed-replace; boundary={MJPEG_BOUNDARY}",
            headers={"Cache-Control": "no-cache, no-store, must-revalidate", "Pragma": "no-cache"},
        )

    @app.route("/recordings/<folder>/playback/audio")
    def recordings_playback_audio(folder):
        try:
            path = recorder.playback_audio_path(folder, _playback_file())
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="audio/wav", max_age=0, as_attachment=False, download_name=path.name)

    @app.route("/recordings/combine", methods=["POST"])
    def recordings_combine():
        body = _json_body()
        try:
            return jsonify(combiner.start(body.get("folder", ""), body.get("sources")))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/combine/settings", methods=["GET", "PUT"])
    def recordings_combine_settings():
        if request.method == "GET":
            return jsonify(combiner.settings())
        body = _json_body()
        try:
            return jsonify(combiner.save_settings(body.get("enabled"), body.get("sources")))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/<folder>/combine")
    def recordings_combine_status(folder):
        try:
            return jsonify(combiner.status(folder))
        except RecordingError as exc:
            return _recording_error(exc)

    @app.route("/recordings/<folder>/combine/file")
    def recordings_combine_file(folder):
        try:
            path = combiner.file_path(folder)
        except RecordingError as exc:
            return _recording_error(exc)
        return send_file(path, mimetype="video/mp4", max_age=0, as_attachment=True, download_name=path.name)

    @app.teardown_appcontext
    def _teardown(_exc):
        return None

    return app


def shutdown_app(app: Flask) -> None:
    combiner = app.config.get("CROWFEED_COMBINER")
    if combiner is not None:
        combiner.close()
    recorder = app.config.get("CROWFEED_RECORDER")
    stop = app.config.get("CROWFEED_LOG_STOP")
    if stop is not None:
        stop.set()
    hub = app.config.get("CROWFEED_HUB")
    capture_stop = app.config.get("CROWFEED_CAPTURE_STOP")
    screen_thread = app.config.get("CROWFEED_SCREEN_THREAD")
    audio = app.config.get("CROWFEED_AUDIO")
    speaker_tap = app.config.get("CROWFEED_SPEAKER_TAP")
    if capture_stop is not None:
        capture_stop.set()
    if screen_thread is not None:
        screen_thread.join(timeout=2.0)
    if audio is not None and speaker_tap is not None:
        remover = getattr(audio, "remove_play_listener", None)
        if callable(remover):
            remover(speaker_tap)
    if recorder is not None:
        if hub is not None:
            hub.remove_frame_listener(recorder.add_frame)
            hub.remove_camera_listener(recorder.add_camera_frame)
            hub.remove_audio_listener(recorder.add_audio)
        recorder.close()
    if hub is not None:
        hub.close()
