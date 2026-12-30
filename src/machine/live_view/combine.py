"""Combine a recording's camera, screen, mic, and speaker tracks into one MP4."""

from __future__ import annotations

import json
import os
import shutil
import struct
import subprocess
import threading
import wave
from pathlib import Path
from typing import Optional

from live_view.recorder import (
    CAMERA_NAME,
    MIC_NAME,
    SCREEN_NAME,
    SPEAKER_NAME,
    Recorder,
    RecordingError,
    jpeg_size,
    safe_name,
    utc_now,
)

COMBINED_NAME = "combined.mp4"
VIDEO_SOURCES = ("camera", "screen")
AUDIO_SOURCES = ("mic", "speaker")
SOURCES = VIDEO_SOURCES + AUDIO_SOURCES
SETTINGS_NAME = ".combine.json"
DEFAULT_FILES = {"camera": CAMERA_NAME, "screen": SCREEN_NAME, "mic": MIC_NAME, "speaker": SPEAKER_NAME}
START_KEYS = {"camera": "video_start", "screen": "screen_start", "mic": "audio_start", "speaker": "speaker_start"}


def ffmpeg_path() -> Optional[str]:
    return os.environ.get("CROWFEED_FFMPEG") or shutil.which("ffmpeg")


def source_files(directory: Path, meta: dict) -> dict:
    mapped = meta.get("files") or {}
    found = {}
    for source, default in DEFAULT_FILES.items():
        try:
            name = safe_name(str(mapped.get(source) or default))
        except RecordingError:
            name = default
        if (directory / name).is_file():
            found[source] = name
    return found


def clean_sources(sources) -> list[str]:
    if sources is None:
        return list(SOURCES)
    if not isinstance(sources, (list, tuple)):
        raise RecordingError("invalid sources")
    chosen = {str(item or "").strip().lower() for item in sources}
    if chosen - set(SOURCES):
        raise RecordingError("invalid sources")
    if not chosen & set(VIDEO_SOURCES):
        raise RecordingError("choose the camera or the screen")
    return [source for source in SOURCES if source in chosen]


def avi_summary(path: Path) -> tuple[int, int, int]:
    """Frame count, width, and height from a CrowFeed AVI header."""
    with Path(path).open("rb") as handle:
        head = handle.read(64 * 1024)
    avih = head.find(b"avih")
    movi = head.find(b"movi")
    if avih < 0 or movi < 0 or len(head) < avih + 28:
        return 0, 0, 0
    frames = struct.unpack("<I", head[avih + 24 : avih + 28])[0]
    if not frames:
        return 0, 0, 0
    width, height = jpeg_size(head[movi + 12 :])
    return frames, width, height


def wav_seconds(path: Path) -> float:
    """Length of a PCM WAV without reading its samples."""
    try:
        with wave.open(str(path), "rb") as handle:
            rate = handle.getframerate()
            return handle.getnframes() / rate if rate else 0.0
    except (wave.Error, EOFError, OSError):
        return 0.0


def _even(value: float) -> int:
    return max(2, int(round(value / 2.0)) * 2)


def plan_tracks(directory: Path, meta: dict, sources: list[str]) -> list[dict]:
    """The usable chosen tracks, each with its start time and real length."""
    files = source_files(directory, meta)
    nominal = max(float(meta.get("fps") or 8.0), 1.0)
    end = float(meta.get("ended") or 0.0)
    if not end and "speaker" in files and meta.get("speaker_start"):
        seconds = wav_seconds(directory / files["speaker"])
        if seconds:
            end = float(meta["speaker_start"]) + seconds

    tracks = []
    for source in sources:
        name = files.get(source)
        if not name:
            continue
        path = directory / name
        start = float(meta.get(START_KEYS[source]) or 0.0)
        track = {"source": source, "path": path, "start": start}
        if source in VIDEO_SOURCES:
            frames, width, height = avi_summary(path)
            if not frames:
                continue
            length = frames / nominal
            if end and start and end - start > 0.5:
                length = end - start
            track.update(width=width, height=height, length=length, speed=(frames / nominal) / length)
        else:
            seconds = wav_seconds(path)
            if not seconds:
                continue
            track.update(length=seconds)
        tracks.append(track)

    starts = [track["start"] for track in tracks if track["start"]]
    origin = min(starts) if starts else 0.0
    for track in tracks:
        track["offset"] = max(0.0, track["start"] - origin) if track["start"] else 0.0
    return tracks


def ffmpeg_command(ffmpeg: str, tracks: list[dict], dest: Path, fps: float = 8.0) -> list[str]:
    videos = [track for track in tracks if track["source"] in VIDEO_SOURCES]
    audios = [track for track in tracks if track["source"] in AUDIO_SOURCES]
    if not videos:
        raise RecordingError("no video to combine", 404)
    ordered = videos + audios
    duration = max(track["offset"] + track["length"] for track in ordered)

    main = videos[0]
    scale = max(1.0, 960.0 / main["width"]) if main["source"] == "camera" else 1.0
    width, height = _even(main["width"] * scale), _even(main["height"] * scale)

    def video_chain(index: int, track: dict, w: int, h: int, label: str, extra: str = "") -> str:
        chain = f"[{index}:v]setpts=(PTS-STARTPTS)/{track['speed']:.6f},fps={fps:g},scale={w}:{h}{extra}"
        if track["offset"] > 0:
            chain += f",tpad=start_duration={track['offset']:.3f}:start_mode=clone"
        return chain + f",tpad=stop_mode=clone:stop_duration={duration:.3f}[{label}]"

    filters = [video_chain(0, main, width, height, "main")]
    video_out = "main"
    if len(videos) > 1:
        inset = videos[1]
        inset_w = _even(width * 0.4)
        inset_h = _even(inset_w * inset["height"] / inset["width"])
        border = f",pad={inset_w + 6}:{inset_h + 6}:3:3:color=0xE8BC40"
        filters.append(video_chain(1, inset, inset_w, inset_h, "inset", border))
        margin = _even(width * 0.02)
        filters.append(f"[main][inset]overlay=W-w-{margin}:H-h-{margin}[both]")
        video_out = "both"
    filters.append(f"[{video_out}]format=yuv420p[v]")

    labels = []
    for number, track in enumerate(audios):
        index = len(videos) + number
        delay = int(round(track["offset"] * 1000))
        chain = f"[{index}:a]aresample=44100,aformat=sample_fmts=fltp:channel_layouts=stereo"
        if delay:
            chain += f",adelay={delay}|{delay}"
        filters.append(chain + f"[a{number}]")
        labels.append(f"[a{number}]")
    if len(labels) > 1:
        filters.append(f"{''.join(labels)}amix=inputs={len(labels)}:duration=longest,volume={len(labels)}[a]")
        audio_out = "[a]"
    elif labels:
        audio_out = labels[0]
    else:
        audio_out = ""

    command = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y"]
    for track in ordered:
        command += ["-i", str(track["path"])]
    command += ["-filter_complex", ";".join(filters), "-map", "[v]"]
    if audio_out:
        command += ["-map", audio_out, "-c:a", "aac", "-b:a", "128k"]
    command += [
        "-c:v", "libx264", "-preset", "veryfast", "-crf", "23",
        "-t", f"{duration:.3f}", "-movflags", "+faststart", "-f", "mp4", str(dest),
    ]
    return command


class Combiner:
    """Runs one combine job at a time in the background."""

    def __init__(self, recorder: Recorder):
        self.recorder = recorder
        self._lock = threading.Lock()
        self._run_lock = threading.Lock()
        self._jobs: dict[str, dict] = {}
        self._threads: list[threading.Thread] = []
        self._process: Optional[subprocess.Popen] = None
        self._closed = False

    def settings(self) -> dict:
        try:
            data = json.loads((self.recorder.recordings_dir / SETTINGS_NAME).read_text(encoding="utf-8"))
            return {"ok": True, "enabled": bool(data.get("enabled")), "sources": clean_sources(data.get("sources"))}
        except (OSError, ValueError, AttributeError, RecordingError):
            return {"ok": True, "enabled": False, "sources": list(SOURCES)}

    def save_settings(self, enabled, sources) -> dict:
        chosen = clean_sources(sources)
        path = self.recorder.recordings_dir / SETTINGS_NAME
        path.write_text(json.dumps({"enabled": bool(enabled), "sources": chosen}), encoding="utf-8")
        return self.settings()

    def after_recording(self, folder: str) -> None:
        settings = self.settings()
        if not settings["enabled"]:
            return
        try:
            self.start(folder, settings["sources"])
        except RecordingError:
            pass

    def start(self, folder: str, sources) -> dict:
        directory = self.recorder._ready_folder(folder)
        chosen = clean_sources(sources)
        ffmpeg = ffmpeg_path()
        if not ffmpeg:
            raise RecordingError("Install ffmpeg on the machine to combine recordings.", 503)
        meta = self.recorder._read_meta(directory)
        available = source_files(directory, meta)
        if not any(source in available for source in chosen if source in VIDEO_SOURCES):
            raise RecordingError("no video to combine", 404)
        key = str(meta.get("created") or directory.name)
        with self._lock:
            if self._closed:
                raise RecordingError("machine is stopping", 503)
            job = self._jobs.get(key)
            if job and job["state"] == "working":
                raise RecordingError("already combining this recording", 409)
            job = {"state": "working", "sources": chosen, "error": ""}
            self._jobs[key] = job
            thread = threading.Thread(
                target=self._run, args=(ffmpeg, directory, key, job), name="crowfeed-combine", daemon=True
            )
            self._threads = [item for item in self._threads if item.is_alive()] + [thread]
            thread.start()
        return self.status(directory.name)

    def busy(self, directory: Path) -> bool:
        key = str(self.recorder._read_meta(directory).get("created") or directory.name)
        with self._lock:
            job = self._jobs.get(key)
            return bool(job and job["state"] == "working")

    def _run(self, ffmpeg: str, directory: Path, key: str, job: dict) -> None:
        temp = directory / ".combined.part"
        try:
            with self._run_lock:
                meta = self.recorder._read_meta(directory)
                tracks = plan_tracks(directory, meta, job["sources"])
                command = ffmpeg_command(ffmpeg, tracks, temp, max(float(meta.get("fps") or 8.0), 1.0))
                with self._lock:
                    if self._closed:
                        raise RecordingError("machine is stopping", 503)
                    self._process = subprocess.Popen(
                        command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE
                    )
                    process = self._process
                _out, err = process.communicate()
                with self._lock:
                    self._process = None
                if process.returncode != 0:
                    print(f"combine failed: {err.decode('utf-8', 'replace').strip()[-500:]}", flush=True)
                    raise RecordingError("ffmpeg could not combine this recording", 500)
                with self.recorder._lock:
                    meta = self.recorder._read_meta(directory)
                    files = dict(meta.get("files") or {})
                    name = files.get("combined") or COMBINED_NAME
                    os.replace(temp, directory / name)
                    files["combined"] = name
                    meta["files"] = files
                    used = list(job["sources"])
                    meta["combined"] = {"sources": used, "tracks": [track["source"] for track in tracks]}
                    meta["updated"] = utc_now()
                    self.recorder._write_meta(directory, meta)
                with self._lock:
                    job.update(state="done", sources=used)
        except Exception as exc:
            message = str(exc) if isinstance(exc, RecordingError) else "could not combine this recording"
            with self._lock:
                job.update(state="failed", error=message)
        finally:
            try:
                temp.unlink(missing_ok=True)
            except OSError:
                pass

    def _combined(self, directory: Path, meta: dict) -> Optional[Path]:
        name = (meta.get("files") or {}).get("combined")
        if not name:
            return None
        try:
            path = directory / safe_name(str(name))
        except RecordingError:
            return None
        return path if path.is_file() else None

    def status(self, folder: str) -> dict:
        directory = self.recorder._folder_path(folder)
        meta = self.recorder._read_meta(directory)
        key = str(meta.get("created") or directory.name)
        path = self._combined(directory, meta)
        with self._lock:
            job = dict(self._jobs.get(key) or {})
        state = job.get("state") or ("done" if path else "none")
        sources = job.get("sources") or (meta.get("combined") or {}).get("sources") or []
        return {
            "ok": True,
            "folder": directory.name,
            "state": state,
            "sources": sources,
            "available": list(source_files(directory, meta)),
            "file": path.name if path else None,
            "size": path.stat().st_size if path else 0,
            "error": job.get("error") or "",
        }

    def file_path(self, folder: str) -> Path:
        directory = self.recorder._folder_path(folder)
        path = self._combined(directory, self.recorder._read_meta(directory))
        if path is None:
            raise RecordingError("combined video not found", 404)
        return path

    def close(self) -> None:
        with self._lock:
            self._closed = True
            if self._process is not None:
                self._process.kill()
            threads = list(self._threads)
        for thread in threads:
            thread.join(timeout=3.0)
