"""Live view web page: MJPEG camera plus synchronized mic audio, served by Flask."""

from __future__ import annotations

import json
import struct
import threading
import time
from pathlib import Path

from flask import Flask, Response, jsonify, render_template, request

PACKAGE_DIR = Path(__file__).resolve().parent

AUDIO_MAGIC = b"CFAD"
MJPEG_BOUNDARY = "crowfeedframe"


class LiveHub:
    """Fan-out latest camera frames and mic chunks to HTTP clients."""

    def __init__(self, camera, mic):
        self.camera = camera
        self.mic = mic
        self.sample_rate = int(getattr(mic, "sample_rate", 16000))
        self.channels = int(getattr(mic, "channels", 1))
        self.sample_width = int(getattr(mic, "sample_width", 2))
        self._lock = threading.Lock()
        self._frame_ready = threading.Condition(self._lock)
        self._audio_ready = threading.Condition(self._lock)
        self._latest_jpeg = b""
        self._latest_video_ts = 0.0
        self._frame_id = 0
        self._latest_audio = b""
        self._latest_audio_ts = 0.0
        self._audio_id = 0
        self._audio_seq = 0
        self._stop = threading.Event()
        self._threads = []
        self._started = False

    def start(self) -> None:
        if self._started:
            return
        self._started = True
        video_thread = threading.Thread(target=self._pump_video, name="crowfeed-video", daemon=True)
        audio_thread = threading.Thread(target=self._pump_audio, name="crowfeed-audio", daemon=True)
        self._threads = [video_thread, audio_thread]
        video_thread.start()
        audio_thread.start()

    def close(self) -> None:
        self._stop.set()
        try:
            self.camera.close()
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
            return {
                "ok": True,
                "server_time": time.time(),
                "video_ts": self._latest_video_ts,
                "audio_ts": self._latest_audio_ts,
                "sample_rate": self.sample_rate,
                "channels": self.channels,
            }

    def wait_frame(self, last_id: int, timeout: float = 1.0):
        deadline = time.time() + timeout
        with self._frame_ready:
            while not self._stop.is_set() and self._frame_id == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._frame_ready.wait(remaining)
            return self._latest_jpeg, self._latest_video_ts, self._frame_id

    def wait_audio(self, last_id: int, timeout: float = 1.0):
        deadline = time.time() + timeout
        with self._audio_ready:
            while not self._stop.is_set() and self._audio_id == last_id:
                remaining = deadline - time.time()
                if remaining <= 0:
                    break
                self._audio_ready.wait(remaining)
            return self._latest_audio, self._latest_audio_ts, self._audio_id, self._audio_seq

    def stopped(self) -> bool:
        return self._stop.is_set()

    def _pump_video(self) -> None:
        try:
            for jpeg in self.camera.frames():
                if self._stop.is_set():
                    break
                if not jpeg:
                    continue
                timestamp = float(getattr(self.camera, "last_timestamp", 0.0) or time.time())
                with self._frame_ready:
                    self._latest_jpeg = jpeg
                    self._latest_video_ts = timestamp
                    self._frame_id += 1
                    self._frame_ready.notify_all()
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
                timestamp = float(getattr(self.mic, "last_timestamp", 0.0) or time.time())
                with self._audio_ready:
                    self._latest_audio = chunk
                    self._latest_audio_ts = timestamp
                    self._audio_id += 1
                    self._audio_seq += 1
                    self._audio_ready.notify_all()
        except Exception:
            if not self._stop.is_set():
                self._stop.set()


def pack_audio_frame(seq: int, timestamp: float, payload: bytes) -> bytes:
    header = struct.pack("<4sIdI", AUDIO_MAGIC, int(seq) & 0xFFFFFFFF, float(timestamp), len(payload))
    return header + payload


def create_app(camera, mic, store=None) -> Flask:
    """Serve this camera and mic. shutdown_app() closes both."""
    hub = LiveHub(camera, mic)
    hub.start()
    log_stop = threading.Event()

    app = Flask(
        __name__,
        template_folder=str(PACKAGE_DIR / "templates"),
        static_folder=str(PACKAGE_DIR / "static"),
    )
    app.config["CROWFEED_HUB"] = hub
    app.config["CROWFEED_STORE"] = store
    app.config["CROWFEED_LOG_STOP"] = log_stop

    @app.route("/")
    def index():
        return render_template("live.html")

    @app.route("/health")
    def health():
        return jsonify({"ok": True, "status": "ok"})

    @app.route("/sync")
    def sync():
        return jsonify(hub.snapshot())

    @app.route("/video")
    def video():
        def generate():
            last_id = 0
            while not hub.stopped():
                jpeg, timestamp, frame_id = hub.wait_frame(last_id, timeout=1.0)
                if not jpeg or frame_id == last_id:
                    continue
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
        limit_raw = request.args.get("limit")
        limit = None
        if limit_raw not in (None, ""):
            try:
                limit = int(limit_raw)
            except ValueError:
                return None, (jsonify({"ok": False, "error": "limit must be an integer"}), 400)
        return (event_type, text, since, limit), None

    def _current_stats():
        store = app.config.get("CROWFEED_STORE")
        sample = store.latest_stats() if store is not None else None
        if sample is None:
            from store.stats import read_stats

            sample = read_stats()
        return sample

    def _log_snapshot(event_type, text, since, limit):
        store = app.config.get("CROWFEED_STORE")
        events = []
        if store is not None:
            events = store.query_events(
                event_type=event_type,
                text=text,
                since=since,
                limit=limit,
            )
        sample = _current_stats()
        return {
            "ok": True,
            "events": events,
            "timestamp": sample.get("timestamp"),
            "temperature_c": sample.get("temperature_c"),
            "free_memory_bytes": sample.get("free_memory_bytes"),
        }

    @app.route("/logs")
    def logs():
        parsed, error = _parse_log_query()
        if error is not None:
            return error
        event_type, text, since, limit = parsed
        snapshot = _log_snapshot(event_type, text, since, limit)
        return jsonify({"ok": True, "events": snapshot["events"]})

    @app.route("/logs/stats")
    def logs_stats():
        sample = _current_stats()
        return jsonify(
            {
                "ok": True,
                "timestamp": sample.get("timestamp"),
                "temperature_c": sample.get("temperature_c"),
                "free_memory_bytes": sample.get("free_memory_bytes"),
            }
        )

    @app.route("/logs/stream")
    def logs_stream():
        parsed, error = _parse_log_query()
        if error is not None:
            return error
        event_type, text, since, limit = parsed

        def generate():
            last = None
            while not log_stop.is_set() and not hub.stopped():
                payload = _log_snapshot(event_type, text, since, limit)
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
        def generate():
            last_id = 0
            while not hub.stopped():
                chunk, timestamp, audio_id, seq = hub.wait_audio(last_id, timeout=1.0)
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

    @app.teardown_appcontext
    def _teardown(_exc):
        return None

    return app


def shutdown_app(app: Flask) -> None:
    stop = app.config.get("CROWFEED_LOG_STOP")
    if stop is not None:
        stop.set()
    hub = app.config.get("CROWFEED_HUB")
    if hub is not None:
        hub.close()
