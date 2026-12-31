"""Record camera, microphone, speaker output, screen, and a logs snapshot."""

from __future__ import annotations

import json
import os
import re
import shutil
import struct
import subprocess
import tempfile
import threading
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Optional

from live_view.speaker_mix import (
    SPEAKER_CHANNELS,
    SPEAKER_RATE,
    SPEAKER_WIDTH,
    mix_cues,
)

META_NAME = "recording.json"
STILL_NAME = "main_camera_still.jpg"
CAMERA_NAME = "main_camera.avi"
MIC_NAME = "microphone.wav"
LOGS_NAME = "machine_logs.jsonl"
SPEAKER_NAME = "speaker_audio.wav"
SPEAKER_CUES_NAME = "speaker_cues.jsonl"
SCREEN_NAME = "game_display.avi"
SCREEN_STILL_NAME = "game_display_still.jpg"
COMBINED_NAME = "combined.mp4"
GAPS = ("speaker", "screen")
COUNTER_NAME = ".counter"

#: Each track's file name, followed by the names older recordings used.
FILE_NAMES = {
    "camera": (CAMERA_NAME, "camera.avi"),
    "still": (STILL_NAME, "still.jpg"),
    "mic": (MIC_NAME, "mic.wav"),
    "logs": (LOGS_NAME, "logs.jsonl"),
    "speaker": (SPEAKER_NAME, "speaker.wav"),
    "speaker_cues": (SPEAKER_CUES_NAME, "speaker.jsonl"),
    "screen": (SCREEN_NAME, "screen.avi"),
    "screen_still": (SCREEN_STILL_NAME, "screen.jpg"),
    "combined": (COMBINED_NAME,),
}
DECODED_VIDEO = (".mp4", ".mov", ".m4v", ".mkv", ".webm")
DECODED_AUDIO_RATE = 22050
DECODE_TIMEOUT = 600
_CACHE_LIMIT = 4

_SAFE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._ -]{0,79}$")
_RESERVED = {
    "con",
    "prn",
    "aux",
    "nul",
    *(f"com{i}" for i in range(1, 10)),
    *(f"lpt{i}" for i in range(1, 10)),
}


class RecordingError(Exception):
    """A recording request that the caller can fix, such as a bad name."""

    def __init__(self, message: str, status: int = 400):
        super().__init__(message)
        self.status = status


def utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _parse_time(value) -> Optional[datetime]:
    text = str(value or "").strip()
    if not text:
        return None
    try:
        stamp = datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return None
    if stamp.tzinfo is None:
        return stamp.replace(tzinfo=timezone.utc)
    return stamp


def safe_name(name: str) -> str:
    """A single path segment that is safe as a folder or file name."""
    text = str(name or "").strip()
    if not _SAFE_NAME.match(text) or text in {".", ".."}:
        raise RecordingError("invalid name")
    if text.split(".")[0].lower() in _RESERVED:
        raise RecordingError("invalid name")
    return text


def track_file(directory: Path, meta: dict, source: str) -> Optional[str]:
    """The file holding [source], from the meta files map or its known names."""
    mapped = meta.get("files") if isinstance(meta.get("files"), dict) else {}
    candidates = [mapped.get(source), *FILE_NAMES.get(source, ())]
    for candidate in candidates:
        if not candidate:
            continue
        try:
            name = safe_name(str(candidate))
        except RecordingError:
            continue
        if (Path(directory) / name).is_file():
            return name
    return None


def extra_camera_key(camera_id: str, taken=()) -> str:
    """A file stem for another camera view, such as usb_camera."""
    slug = re.sub(r"[^a-z0-9]+", "_", str(camera_id or "").lower()).strip("_")[:40] or "extra"
    if "camera" not in slug:
        slug = f"{slug}_camera"
    reserved = {name.split(".")[0] for names in FILE_NAMES.values() for name in names} | set(FILE_NAMES)
    base = slug
    number = 2
    while slug in reserved or slug in taken:
        slug = f"{base}_{number}"
        number += 1
    return slug


def jpeg_size(data: bytes) -> tuple[int, int]:
    """Width and height from a JPEG SOF marker, or 640x480 if none is found."""
    if len(data) < 4 or data[:2] != b"\xff\xd8":
        return 640, 480
    index = 2
    while index < len(data) - 8:
        if data[index] != 0xFF:
            index += 1
            continue
        marker = data[index + 1]
        if marker in (0xD8, 0xD9) or marker == 0x01 or 0xD0 <= marker <= 0xD7:
            index += 2
            continue
        if marker == 0xDA:
            break
        length = struct.unpack(">H", data[index + 2 : index + 4])[0]
        if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
            height, width = struct.unpack(">HH", data[index + 5 : index + 9])
            return int(width), int(height)
        index += 2 + length
    return 640, 480


def file_kind(name: str) -> str:
    lower = name.lower()
    if lower == META_NAME:
        return "meta"
    if lower.endswith((".jpg", ".jpeg", ".png")):
        return "still"
    if lower.endswith((".avi", ".mjpeg", *DECODED_VIDEO)):
        return "video"
    if lower.endswith((".wav", ".pcm", ".mp3", ".ogg")):
        return "audio"
    if lower.endswith((".jsonl", ".log", ".txt")):
        return "logs"
    if lower.endswith(".zip"):
        return "export"
    return "file"


def avi_frame_index(path: Path) -> list[tuple[int, int]]:
    """Byte offset and JPEG size of each MJPEG frame in a CrowFeed AVI."""
    data = Path(path).read_bytes()
    movi = data.find(b"movi")
    if movi < 0:
        return []
    pos = movi + 4
    frames: list[tuple[int, int]] = []
    while pos + 8 <= len(data):
        fourcc = data[pos : pos + 4]
        size = struct.unpack("<I", data[pos + 4 : pos + 8])[0]
        if fourcc == b"idx1" or fourcc == b"RIFF":
            break
        payload = pos + 8
        if fourcc in (b"00dc", b"00db"):
            frames.append((payload, size))
        padded = size + (size % 2)
        if padded < 0 or payload + padded > len(data) + 1:
            break
        pos = payload + padded
    return frames


def avi_fps(path: Path) -> float:
    """Frames per second from an AVI header, or 0.0."""
    with Path(path).open("rb") as handle:
        head = handle.read(256)
    avih = head.find(b"avih")
    if avih < 0 or len(head) < avih + 12:
        return 0.0
    microsec = struct.unpack("<I", head[avih + 8 : avih + 12])[0]
    return round(1_000_000 / microsec, 3) if microsec else 0.0


def read_avi_frame(path: Path, index: int, frames: Optional[list[tuple[int, int]]] = None) -> bytes:
    if frames is None:
        frames = avi_frame_index(path)
    if index < 0 or index >= len(frames):
        raise RecordingError("frame not found", 404)
    offset, size = frames[index]
    with Path(path).open("rb") as handle:
        handle.seek(offset)
        jpeg = handle.read(size)
    if len(jpeg) < 2 or jpeg[:2] != b"\xff\xd8":
        raise RecordingError("frame not found", 404)
    return jpeg


def read_wav(path: Path) -> dict:
    """PCM WAV fields used for playback."""
    data = Path(path).read_bytes()
    if len(data) < 12 or data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise RecordingError("not a wav file", 400)
    pos = 12
    fmt = None
    pcm = b""
    while pos + 8 <= len(data):
        chunk = data[pos : pos + 4]
        size = struct.unpack("<I", data[pos + 4 : pos + 8])[0]
        body = data[pos + 8 : pos + 8 + size]
        if chunk == b"fmt " and len(body) >= 16:
            audio_format, channels, sample_rate, _byte_rate, _align, bits = struct.unpack(
                "<HHIIHH", body[:16]
            )
            fmt = {
                "audio_format": int(audio_format),
                "channels": int(channels),
                "sample_rate": int(sample_rate),
                "sample_width": max(int(bits) // 8, 1),
            }
        elif chunk == b"data":
            pcm = body
        pos += 8 + size + (size % 2)
    if fmt is None:
        raise RecordingError("wav fmt missing", 400)
    duration = 0.0
    frame_bytes = fmt["channels"] * fmt["sample_width"]
    if frame_bytes and fmt["sample_rate"]:
        duration = (len(pcm) / frame_bytes) / float(fmt["sample_rate"])
    return {**fmt, "pcm_bytes": len(pcm), "duration": duration}


class MjpegAviWriter:
    """Write JPEG frames as an MJPEG AVI without ffmpeg."""

    def __init__(self, path: Path, width: int, height: int, fps: float):
        self.path = Path(path)
        self.width = max(int(width), 1)
        self.height = max(int(height), 1)
        self.fps = max(float(fps), 1.0)
        self._handle = self.path.open("wb")
        self._frames: list[tuple[int, int]] = []
        self._movi_data = 0
        self._write_headers(0, 0)

    def write(self, jpeg: bytes) -> None:
        if not jpeg:
            return
        payload = jpeg if len(jpeg) % 2 == 0 else jpeg + b"\x00"
        offset = self._handle.tell()
        self._handle.write(b"00dc")
        self._handle.write(struct.pack("<I", len(jpeg)))
        self._handle.write(payload)
        # idx1 offsets are from the 'movi' fourcc.
        movi_fourcc = 12 + 8 + self._hdrl_size() + 8
        self._frames.append((offset - movi_fourcc, len(jpeg)))
        self._movi_data += 8 + len(payload)

    def close(self) -> None:
        if self._handle.closed:
            return
        self._handle.flush()
        frame_count = len(self._frames)
        max_frame = max((size for _offset, size in self._frames), default=0)
        self._handle.seek(0)
        self._write_headers(frame_count, max_frame)
        self._handle.seek(0, 2)
        self._handle.write(b"idx1")
        self._handle.write(struct.pack("<I", 16 * frame_count))
        for offset, size in self._frames:
            self._handle.write(b"00dc")
            self._handle.write(struct.pack("<III", 0x10, offset, size))
        riff_size = self._handle.tell() - 8
        self._handle.seek(4)
        self._handle.write(struct.pack("<I", riff_size))
        self._handle.close()

    def _hdrl_size(self) -> int:
        # LIST hdrl payload: avih chunk + LIST strl
        return 4 + (8 + 56) + (8 + 4 + (8 + 56) + (8 + 40))

    def _write_headers(self, frame_count: int, max_frame: int) -> None:
        microsec = int(round(1_000_000 / self.fps))
        hdrl_payload = self._hdrl_size()
        strl_payload = 4 + (8 + 56) + (8 + 40)
        movi_payload = 4 + self._movi_data
        handle = self._handle
        handle.write(b"RIFF")
        handle.write(struct.pack("<I", 0))
        handle.write(b"AVI ")
        handle.write(b"LIST")
        handle.write(struct.pack("<I", hdrl_payload))
        handle.write(b"hdrl")
        handle.write(b"avih")
        handle.write(struct.pack("<I", 56))
        handle.write(
            struct.pack(
                "<IIIIIIIIII4I",
                microsec,
                max_frame * int(self.fps),
                0,
                0x10,
                frame_count,
                0,
                1,
                max_frame,
                self.width,
                self.height,
                0,
                0,
                0,
                0,
            )
        )
        handle.write(b"LIST")
        handle.write(struct.pack("<I", strl_payload))
        handle.write(b"strl")
        handle.write(b"strh")
        handle.write(struct.pack("<I", 56))
        handle.write(b"vids")
        handle.write(b"MJPG")
        handle.write(
            struct.pack(
                "<IHHIIIIIIIIhhhh",
                0,
                0,
                0,
                0,
                1,
                int(round(self.fps)),
                0,
                frame_count,
                max_frame,
                0xFFFFFFFF,
                0,
                0,
                0,
                self.width,
                self.height,
            )
        )
        handle.write(b"strf")
        handle.write(struct.pack("<I", 40))
        handle.write(
            struct.pack(
                "<IiiHH4sIiiII",
                40,
                self.width,
                self.height,
                1,
                24,
                b"MJPG",
                self.width * self.height * 3,
                0,
                0,
                0,
                0,
            )
        )
        handle.write(b"LIST")
        handle.write(struct.pack("<I", movi_payload))
        handle.write(b"movi")


class WavWriter:
    """16-bit PCM WAV, sizes patched on close."""

    def __init__(self, path: Path, sample_rate: int, channels: int, sample_width: int):
        self.path = Path(path)
        self.sample_rate = int(sample_rate)
        self.channels = int(channels)
        self.sample_width = int(sample_width)
        self._handle = self.path.open("wb")
        self._data_bytes = 0
        self._write_header()

    def write(self, pcm: bytes) -> None:
        if not pcm:
            return
        self._handle.write(pcm)
        self._data_bytes += len(pcm)

    def close(self) -> None:
        if self._handle.closed:
            return
        self._handle.seek(0)
        self._write_header()
        self._handle.close()

    def _write_header(self) -> None:
        byte_rate = self.sample_rate * self.channels * self.sample_width
        block_align = self.channels * self.sample_width
        bits = self.sample_width * 8
        self._handle.write(b"RIFF")
        self._handle.write(struct.pack("<I", 36 + self._data_bytes))
        self._handle.write(b"WAVE")
        self._handle.write(b"fmt ")
        self._handle.write(struct.pack("<IHHIIHH", 16, 1, self.channels, self.sample_rate, byte_rate, block_align, bits))
        self._handle.write(b"data")
        self._handle.write(struct.pack("<I", self._data_bytes))


def _signature(path: Path) -> tuple:
    stat = Path(path).stat()
    return (str(Path(path).resolve()), stat.st_size, stat.st_mtime_ns)


class MediaCache:
    """AVI frame indexes and ffmpeg-decoded videos, kept per file version."""

    def __init__(self, limit: int = _CACHE_LIMIT):
        self.limit = limit
        self._lock = threading.Lock()
        self._indexes: dict[tuple, list[tuple[int, int]]] = {}
        self._decoded: dict[tuple, dict] = {}
        self._decoding: dict[tuple, threading.Lock] = {}
        self._root: Optional[Path] = None

    def index(self, path: Path) -> list[tuple[int, int]]:
        key = _signature(path)
        with self._lock:
            known = self._indexes.pop(key, None)
            if known is not None:
                self._indexes[key] = known
                return known
        frames = avi_frame_index(path)
        with self._lock:
            self._indexes[key] = frames
            while len(self._indexes) > self.limit * 4:
                self._indexes.pop(next(iter(self._indexes)))
        return frames

    def decode(self, path: Path, fps: float) -> dict:
        key = _signature(path)
        with self._lock:
            known = self._decoded.pop(key, None)
            if known is not None:
                self._decoded[key] = known
                return known
            gate = self._decoding.setdefault(key, threading.Lock())
            if self._root is None:
                self._root = Path(tempfile.mkdtemp(prefix="crowfeed-playback-"))
            root = self._root
        with gate:
            with self._lock:
                known = self._decoded.get(key)
            if known is not None:
                return known
            try:
                folder = Path(tempfile.mkdtemp(dir=root))
            except OSError as exc:
                raise RecordingError("machine is stopping", 503) from exc
            try:
                entry = self._run(path, folder, fps)
            except BaseException:
                shutil.rmtree(folder, ignore_errors=True)
                with self._lock:
                    self._decoding.pop(key, None)
                raise
            with self._lock:
                self._decoding.pop(key, None)
                if self._root != root:
                    shutil.rmtree(folder, ignore_errors=True)
                    raise RecordingError("machine is stopping", 503)
                self._decoded[key] = entry
                while len(self._decoded) > self.limit:
                    old = self._decoded.pop(next(iter(self._decoded)))
                    shutil.rmtree(old["folder"], ignore_errors=True)
            return entry

    def _run(self, path: Path, folder: Path, fps: float) -> dict:
        ffmpeg = os.environ.get("CROWFEED_FFMPEG") or shutil.which("ffmpeg")
        if not ffmpeg:
            raise RecordingError("Install ffmpeg on the machine to play this video.", 503)
        video = folder / "frames.avi"
        audio = folder / "audio.wav"
        base = [ffmpeg, "-hide_banner", "-loglevel", "error", "-nostdin", "-y", "-i", str(path)]
        scale = f"fps={fps:g},scale='min(960,iw)':-2"
        if not self._ffmpeg(base + ["-map", "0:v:0", "-vf", scale, "-c:v", "mjpeg", "-q:v", "5", "-f", "avi", str(video)]):
            raise RecordingError("ffmpeg could not read this video", 422)
        has_audio = self._ffmpeg(
            base + ["-map", "0:a:0", "-vn", "-ac", "1", "-ar", str(DECODED_AUDIO_RATE), "-c:a", "pcm_s16le", "-f", "wav", str(audio)]
        )
        return {"folder": folder, "video": video, "audio": audio if has_audio else None, "fps": fps}

    @staticmethod
    def _ffmpeg(command: list[str]) -> bool:
        try:
            done = subprocess.run(
                command, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                timeout=DECODE_TIMEOUT,
            )
        except (OSError, subprocess.TimeoutExpired):
            return False
        return done.returncode == 0

    def close(self) -> None:
        with self._lock:
            self._indexes.clear()
            self._decoded.clear()
            root, self._root = self._root, None
        if root is not None:
            shutil.rmtree(root, ignore_errors=True)


class _ExtraCamera:
    def __init__(self, camera_id: str, key: str, name: str, fps: float):
        self.camera_id = camera_id
        self.key = key
        self.name = name
        self.fps = fps
        self.avi: Optional[MjpegAviWriter] = None
        self.still = b""
        self.start = 0.0

    @property
    def video_name(self) -> str:
        return f"{self.key}.avi"

    @property
    def still_name(self) -> str:
        return f"{self.key}_still.jpg"


class Recorder:
    """One recording at a time, stored as a folder under recordings_dir."""

    def __init__(
        self,
        recordings_dir: Path,
        log_path: Optional[Path] = None,
        sample_rate: int = 16000,
        channels: int = 1,
        sample_width: int = 2,
        fps: float = 8.0,
        width: int = 640,
        height: int = 480,
    ):
        self.recordings_dir = Path(recordings_dir)
        self.recordings_dir.mkdir(parents=True, exist_ok=True)
        self.log_path = Path(log_path) if log_path else None
        self.sample_rate = int(sample_rate)
        self.channels = int(channels)
        self.sample_width = int(sample_width)
        self.fps = float(fps)
        self.width = int(width)
        self.height = int(height)
        self._lock = threading.Lock()
        self._active = False
        self._folder: Optional[Path] = None
        self._created = ""
        self._avi: Optional[MjpegAviWriter] = None
        self._wav: Optional[WavWriter] = None
        self._screen_avi: Optional[MjpegAviWriter] = None
        self._still = b""
        self._screen_still = b""
        self._video_start = 0.0
        self._audio_start = 0.0
        self._speaker_start = 0.0
        self._screen_start = 0.0
        self._ended = 0.0
        self.is_busy = lambda directory: False
        self._frame_count = 0
        self._screen_frame_count = 0
        self._speaker_cues: list[dict] = []
        self.capture_speaker = False
        self.capture_screen = False
        self.screen_width = 1024
        self.screen_height = 600
        self._extra_sources: dict[str, tuple[str, str, float]] = {}
        self._extras: dict[str, _ExtraCamera] = {}
        self._media = MediaCache()
        self._default_view = ""

    def add_camera(self, camera_id: str, name: str = "", fps: float = 0.0) -> str:
        """Record another camera view to its own AVI and still."""
        with self._lock:
            known = self._extra_sources.get(camera_id)
            if known is not None:
                return known[0]
            key = extra_camera_key(camera_id, {item[0] for item in self._extra_sources.values()})
            self._extra_sources[camera_id] = (key, name or camera_id, float(fps or self.fps))
            return key

    def recording(self) -> bool:
        with self._lock:
            return self._active

    def current_name(self) -> Optional[str]:
        with self._lock:
            return self._folder.name if self._folder is not None else None

    def start(self, default_view: str = "") -> dict:
        """Start recording. default_view picks the preview and main playback."""
        with self._lock:
            if self._active:
                raise RecordingError("already recording", 409)
            name = self._new_folder_name()
            folder = self.recordings_dir / name
            folder.mkdir(parents=False, exist_ok=False)
            created = utc_now()
            self._folder = folder
            self._created = created
            self._default_view = str(default_view or "")[:80]
            self._still = b""
            self._screen_still = b""
            self._video_start = 0.0
            self._audio_start = 0.0
            self._speaker_start = time.time()
            self._screen_start = 0.0
            self._ended = 0.0
            self._frame_count = 0
            self._screen_frame_count = 0
            self._speaker_cues = []
            self._avi = None
            self._screen_avi = None
            self._extras = {
                camera_id: _ExtraCamera(camera_id, *source) for camera_id, source in self._extra_sources.items()
            }
            self._wav = WavWriter(folder / MIC_NAME, self.sample_rate, self.channels, self.sample_width)
            self._active = True
            meta = self._meta_dict(created, created, recording=True, folder=folder)
            self._write_meta(folder, meta)
            return {"ok": True, "recording": True, "folder": name, "created": created}

    def stop(self) -> dict:
        with self._lock:
            if not self._active or self._folder is None:
                raise RecordingError("not recording", 409)
            folder = self._folder
            created = self._created
            self._finish_locked()
            updated = utc_now()
            self._save_locked(folder, created, updated)
            name = folder.name
            self._folder = None
            self._created = ""
            return {"ok": True, "recording": False, "folder": name, "created": created, "updated": updated}

    def close(self) -> None:
        with self._lock:
            if self._active and self._folder is not None:
                folder = self._folder
                created = self._created
                self._finish_locked()
                self._save_locked(folder, created, utc_now())
                self._folder = None
                self._created = ""
        self._media.close()

    def _save_locked(self, folder: Path, created: str, updated: str) -> None:
        self._snapshot_logs(folder)
        if self._still:
            (folder / STILL_NAME).write_bytes(self._still)
        if self._screen_still:
            (folder / SCREEN_STILL_NAME).write_bytes(self._screen_still)
        for extra in self._extras.values():
            if extra.still:
                (folder / extra.still_name).write_bytes(extra.still)
        self._write_meta(folder, self._meta_dict(created, updated, recording=False, folder=folder))

    def add_frame(self, jpeg: bytes, timestamp: float) -> None:
        if not jpeg:
            return
        with self._lock:
            if not self._active or self._folder is None:
                return
            if self._avi is None:
                width, height = jpeg_size(jpeg)
                self.width = width
                self.height = height
                self._avi = MjpegAviWriter(self._folder / CAMERA_NAME, width, height, self.fps)
                self._video_start = float(timestamp or time.time())
            self._avi.write(jpeg)
            self._frame_count += 1
            if not self._still or self._frame_count == 1:
                self._still = jpeg

    def add_camera_frame(self, camera_id: str, jpeg: bytes, timestamp: float) -> None:
        if not jpeg:
            return
        with self._lock:
            if not self._active or self._folder is None:
                return
            extra = self._extras.get(camera_id)
            if extra is None:
                return
            if extra.avi is None:
                width, height = jpeg_size(jpeg)
                extra.avi = MjpegAviWriter(self._folder / extra.video_name, width, height, extra.fps)
                extra.start = float(timestamp or time.time())
                extra.still = jpeg
            extra.avi.write(jpeg)

    def add_audio(self, pcm: bytes, timestamp: float) -> None:
        if not pcm:
            return
        with self._lock:
            if not self._active or self._wav is None:
                return
            if self._audio_start == 0.0:
                self._audio_start = float(timestamp or time.time())
            self._wav.write(pcm)

    def add_screen_frame(self, jpeg: bytes, timestamp: float) -> None:
        if not jpeg:
            return
        with self._lock:
            if not self._active or self._folder is None or not self.capture_screen:
                return
            if self._screen_avi is None:
                width, height = jpeg_size(jpeg)
                self.screen_width = width
                self.screen_height = height
                self._screen_avi = MjpegAviWriter(self._folder / SCREEN_NAME, width, height, self.fps)
                self._screen_start = float(timestamp or time.time())
            self._screen_avi.write(jpeg)
            self._screen_frame_count += 1
            if not self._screen_still or self._screen_frame_count == 1:
                self._screen_still = jpeg

    def add_speaker_cue(self, cue: dict) -> None:
        if not cue:
            return
        with self._lock:
            if not self._active or not self.capture_speaker:
                return
            stored = dict(cue)
            stored.pop("path", None)
            self._speaker_cues.append(stored)

    def list_recordings(self) -> dict:
        folders = []
        if self.recordings_dir.is_dir():
            for path in self.recordings_dir.iterdir():
                if path.is_dir() and path.name != COUNTER_NAME:
                    folders.append(self._folder_info(path))
        folders.sort(key=lambda item: item.get("created") or "", reverse=True)
        return {
            "ok": True,
            "recording": self.recording(),
            "current": self.current_name(),
            "folders": folders,
        }

    def delete_folder(self, folder: str) -> dict:
        src = self._folder_path(folder)
        if self.is_busy(src):
            raise RecordingError("cannot delete while combining", 409)
        with self._lock:
            if self._active and self._folder is not None and self._folder.resolve() == src.resolve():
                raise RecordingError("cannot delete the recording in progress", 409)
            shutil.rmtree(src)
        return {"ok": True, "folder": folder}

    def rename_folder(self, folder: str, name: str) -> dict:
        src = self._folder_path(folder)
        dest_name = safe_name(name)
        dest = self.recordings_dir / dest_name
        if self.is_busy(src):
            raise RecordingError("cannot rename while combining", 409)
        with self._lock:
            if self._active and self._folder is not None and self._folder.resolve() == src.resolve():
                raise RecordingError("cannot rename the recording in progress", 409)
            if dest.exists():
                raise RecordingError("name already used", 409)
            src.rename(dest)
            meta = self._read_meta(dest)
            meta["updated"] = utc_now()
            self._write_meta(dest, meta)
        return {"ok": True, "folder": dest_name}

    def rename_file(self, folder: str, filename: str, name: str) -> dict:
        directory = self._folder_path(folder)
        src_name = safe_name(filename)
        dest_name = safe_name(name)
        src = directory / src_name
        dest = directory / dest_name
        if self.is_busy(directory):
            raise RecordingError("cannot rename while combining", 409)
        with self._lock:
            if self._active and self._folder is not None and self._folder.resolve() == directory.resolve():
                raise RecordingError("cannot rename files while recording", 409)
            if not src.is_file():
                raise RecordingError("file not found", 404)
            if dest.exists():
                raise RecordingError("name already used", 409)
            meta = self._read_meta(directory)
            files = dict(meta.get("files") or {})
            for source in FILE_NAMES:
                if source not in files and track_file(directory, meta, source) == src_name:
                    files[source] = src_name
            if "main_still" not in meta and track_file(directory, meta, "still") == src_name:
                meta["main_still"] = src_name
            src.rename(dest)
            if meta.get("main_still") == src_name:
                meta["main_still"] = dest_name
            for key, value in list(files.items()):
                if value == src_name:
                    files[key] = dest_name
            meta["files"] = files
            meta["updated"] = utc_now()
            self._write_meta(directory, meta)
        return {"ok": True, "folder": directory.name, "file": dest_name}

    def file_path(self, folder: str, filename: str) -> Path:
        directory = self._folder_path(folder)
        path = directory / safe_name(filename)
        if not path.is_file():
            raise RecordingError("file not found", 404)
        return path

    def preview_path(self, folder: str, filename: Optional[str] = None) -> Path:
        directory = self._folder_path(folder)
        meta = self._read_meta(directory)
        if filename:
            target = safe_name(filename)
            kind = file_kind(target)
            if kind == "still":
                path = directory / target
                if path.is_file():
                    return path
            if kind != "video":
                raise RecordingError("no preview", 404)
            still = None
            if target == track_file(directory, meta, "screen"):
                still = track_file(directory, meta, "screen_still")
            elif target == track_file(directory, meta, "camera") and meta.get("main_view"):
                still = track_file(directory, meta, "still")
            elif target != track_file(directory, meta, "camera"):
                mapped = meta.get("files") or {}
                for key, value in mapped.items():
                    if value == target and key != "camera":
                        still = mapped.get(f"{key}_still")
                        break
                if still is None and target.lower().endswith(".avi"):
                    still = f"{target[:-4]}_still.jpg"
            if still:
                try:
                    path = directory / safe_name(str(still))
                    if path.is_file():
                        return path
                except RecordingError:
                    pass
        try:
            path = directory / safe_name(str(meta.get("main_still") or STILL_NAME))
            if path.is_file():
                return path
        except RecordingError:
            pass
        fallback = track_file(directory, meta, "still")
        if fallback:
            return directory / fallback
        raise RecordingError("preview not found", 404)

    def _playback_media(self, folder: str, filename: Optional[str] = None) -> dict:
        """The video and audio files behind one playback request."""
        directory = self._ready_folder(folder)
        meta = self._read_meta(directory)
        sources = self._source_files(directory, meta)
        fps = float(meta.get("fps") or self.fps or 8.0)
        media = {
            "directory": directory,
            "meta": meta,
            "logs": sources.get("logs"),
            "camera": sources.get("camera"),
            "mic": sources.get("mic"),
            "fps": fps,
            "video": None,
            "audio": None,
            "decoded": False,
            "video_start": float(meta.get("video_start") or 0.0),
            "audio_start": float(meta.get("audio_start") or 0.0),
        }
        if media["camera"]:
            media["video"] = directory / media["camera"]
        if media["mic"]:
            media["audio"] = directory / media["mic"]
        if not filename:
            view = str(meta.get("main_view") or "")
            name = track_file(directory, meta, view) if view else None
            if name:
                path = directory / name
                media.update(camera=name, video=path, fps=avi_fps(path) or fps)
                if view == "screen":
                    media["video_start"] = float(meta.get("screen_start") or 0.0)
                for extra in meta.get("extra_cameras") or []:
                    if isinstance(extra, dict) and extra.get("key") == view:
                        media["fps"] = float(extra.get("fps") or media["fps"])
                        media["video_start"] = float(extra.get("start") or 0.0)
            return media

        name = safe_name(filename)
        path = directory / name
        if not path.is_file():
            raise RecordingError("file not found", 404)
        lower = name.lower()
        kind = file_kind(name)
        if kind == "audio":
            if not lower.endswith(".wav"):
                raise RecordingError("only WAV audio can be played", 400)
            media.update(camera=None, video=None, mic=name, audio=path, video_start=0.0, audio_start=0.0)
            return media
        if kind != "video":
            raise RecordingError("this file cannot be played", 400)

        media["camera"] = name
        if lower.endswith(DECODED_VIDEO) or not self._is_mjpeg(path):
            entry = self._media.decode(path, max(fps, 1.0))
            media.update(
                video=entry["video"],
                audio=entry["audio"],
                mic=name if entry["audio"] else None,
                fps=entry["fps"],
                decoded=True,
                video_start=0.0,
                audio_start=0.0,
            )
            return media

        # MJPEG AVI files are picture-only. Sound lives in the WAV tracks.
        media.update(video=path, mic=None, audio=None, audio_start=0.0)
        if name != sources.get("camera"):
            media["fps"] = avi_fps(path) or fps
            if name == track_file(directory, meta, "screen"):
                media["video_start"] = float(meta.get("screen_start") or 0.0)
            else:
                mapped = meta.get("files") or {}
                for extra in meta.get("extra_cameras") or []:
                    if isinstance(extra, dict) and mapped.get(extra.get("key")) == name:
                        media["fps"] = float(extra.get("fps") or media["fps"])
                        media["video_start"] = float(extra.get("start") or 0.0)
        return media

    def _is_mjpeg(self, path: Path) -> bool:
        frames = self._media.index(path)
        if not frames:
            return path.name.lower().endswith(".avi")
        try:
            read_avi_frame(path, 0, frames)
        except RecordingError:
            return False
        return True

    def playback_info(self, folder: str, filename: Optional[str] = None) -> dict:
        media = self._playback_media(folder, filename)
        meta = media["meta"]
        fps = media["fps"]
        frame_count = 0
        width = int(meta.get("width") or self.width)
        height = int(meta.get("height") or self.height)
        video = media["video"]
        if video is not None:
            frames = self._media.index(video)
            frame_count = len(frames)
            if frames:
                width, height = jpeg_size(read_avi_frame(video, 0, frames))
        audio = {
            "sample_rate": int(meta.get("sample_rate") or self.sample_rate),
            "channels": int(meta.get("channels") or self.channels),
            "sample_width": int(meta.get("sample_width") or self.sample_width),
            "duration": 0.0,
            "pcm_bytes": 0,
        }
        mic = media["mic"]
        if media["audio"] is not None:
            try:
                wav = read_wav(media["audio"])
                for key in audio:
                    audio[key] = wav[key]
            except RecordingError:
                if filename and video is None:
                    raise
                mic = None
        video_duration = (frame_count / fps) if fps else 0.0
        return {
            "ok": True,
            "folder": media["directory"].name,
            "file": safe_name(filename) if filename else None,
            "fps": fps,
            "frame_count": frame_count,
            "width": width,
            "height": height,
            "duration": max(video_duration, float(audio.get("duration") or 0.0)),
            "video_start": media["video_start"],
            "audio_start": media["audio_start"],
            "camera": media["camera"],
            "mic": mic,
            "logs": media["logs"],
            "decoded": media["decoded"],
            "has_video": video is not None and frame_count > 0,
            "has_audio": mic is not None and int(audio.get("pcm_bytes") or 0) > 0,
            **audio,
        }

    def playback_frame(self, folder: str, index: int, filename: Optional[str] = None) -> bytes:
        video = self.playback_video_path(folder, filename)
        return read_avi_frame(video, int(index), self._media.index(video))

    def playback_video_path(self, folder: str, filename: Optional[str] = None) -> Path:
        """The MJPEG AVI holding the frames of a playback request."""
        video = self._playback_media(folder, filename)["video"]
        if video is None:
            raise RecordingError("camera recording not found", 404)
        return video

    def playback_audio_path(self, folder: str, filename: Optional[str] = None) -> Path:
        audio = self._playback_media(folder, filename)["audio"]
        if audio is None:
            raise RecordingError("mic recording not found", 404)
        try:
            read_wav(audio)
        except RecordingError as exc:
            raise RecordingError("mic recording not found", 404) from exc
        return audio

    def _ready_folder(self, folder: str) -> Path:
        directory = self._folder_path(folder)
        with self._lock:
            if self._active and self._folder is not None and self._folder.resolve() == directory.resolve():
                raise RecordingError("recording still in progress", 409)
        return directory

    def _source_files(self, directory: Path, meta: dict) -> dict:
        mapped = meta.get("files") if isinstance(meta.get("files"), dict) else {}
        found = {}
        kinds = {"camera": "video", "mic": "audio", "logs": "logs"}
        for source, kind in kinds.items():
            name = track_file(directory, meta, source)
            if name:
                found[source] = name
                continue
            others = {value for key, value in mapped.items() if key != source}
            for key, names in FILE_NAMES.items():
                if key != source:
                    others.update(names)
            for child in sorted(directory.iterdir(), key=lambda item: item.name.lower()):
                lower = child.name.lower()
                if not child.is_file() or lower.startswith(".") or child.name in others:
                    continue
                if file_kind(child.name) != kind:
                    continue
                if source == "camera" and (not lower.endswith(".avi") or lower.endswith("_camera.avi")):
                    continue
                found[source] = child.name
                break
        return found

    def _finish_locked(self) -> None:
        self._active = False
        self._ended = time.time()
        avi = self._avi
        wav = self._wav
        screen_avi = self._screen_avi
        folder = self._folder
        cues = list(self._speaker_cues)
        speaker_start = self._speaker_start or time.time()
        self._avi = None
        self._wav = None
        self._screen_avi = None
        self._speaker_cues = []
        if avi is not None:
            avi.close()
        elif folder is not None:
            MjpegAviWriter(folder / CAMERA_NAME, self.width, self.height, self.fps).close()
        if wav is not None:
            wav.close()
        for extra in self._extras.values():
            if extra.avi is not None:
                extra.avi.close()
                extra.avi = None
        if self.capture_screen and folder is not None:
            if screen_avi is not None:
                screen_avi.close()
            else:
                MjpegAviWriter(folder / SCREEN_NAME, self.screen_width, self.screen_height, self.fps).close()
        if self.capture_speaker and folder is not None:
            self._write_speaker(folder, cues, speaker_start, time.time())

    def _write_speaker(self, folder: Path, cues: list[dict], start: float, end: float) -> None:
        pcm = mix_cues(cues, start, end, SPEAKER_RATE)
        writer = WavWriter(folder / SPEAKER_NAME, SPEAKER_RATE, SPEAKER_CHANNELS, SPEAKER_WIDTH)
        writer.write(pcm)
        writer.close()
        lines = []
        for cue in cues:
            timestamp = float(cue.get("timestamp") or start)
            lines.append(
                json.dumps(
                    {
                        "cue": cue.get("cue"),
                        "timestamp": timestamp,
                        "offset": timestamp - float(start),
                        "duration": float(cue.get("duration") or 0.0),
                    }
                )
            )
        (folder / SPEAKER_CUES_NAME).write_text(("\n".join(lines) + ("\n" if lines else "")), encoding="utf-8")

    def _snapshot_logs(self, folder: Path) -> None:
        dest = folder / LOGS_NAME
        source = self.log_path
        if source is None or not source.is_file():
            from live_view.logs import default_log_path

            fallback = default_log_path()
            if fallback.is_file():
                source = fallback
        if source is not None and source.is_file():
            shutil.copyfile(source, dest)
        else:
            dest.write_text("", encoding="utf-8")

    def _new_folder_name(self) -> str:
        counter = self.recordings_dir / COUNTER_NAME
        try:
            number = max(int(counter.read_text(encoding="utf-8").strip()), 0)
        except (OSError, ValueError):
            number = 0
        taken = {path.name.lower() for path in self.recordings_dir.iterdir()}
        number += 1
        while f"recording {number}" in taken:
            number += 1
        counter.write_text(str(number), encoding="utf-8")
        return f"Recording {number}"

    def _folder_path(self, folder: str) -> Path:
        path = self.recordings_dir / safe_name(folder)
        if not path.is_dir():
            raise RecordingError("folder not found", 404)
        return path

    def _folder_info(self, path: Path) -> dict:
        meta = self._read_meta(path)
        files = []
        for child in sorted(path.iterdir(), key=lambda item: item.name.lower()):
            if child.is_file() and not child.name.startswith("."):
                files.append({"name": child.name, "kind": file_kind(child.name), "size": child.stat().st_size})
        sources = [
            source for source in ("camera", "screen", "mic", "speaker") if track_file(path, meta, source)
        ]
        created = meta.get("created") or datetime.fromtimestamp(path.stat().st_ctime, timezone.utc).isoformat()
        updated = meta.get("updated") or datetime.fromtimestamp(path.stat().st_mtime, timezone.utc).isoformat()
        still = meta.get("main_still") or track_file(path, meta, "still") or STILL_NAME
        rolls, wins, food = self._play_stats(path, meta, created, updated)
        return {
            "name": path.name,
            "created": created,
            "updated": updated,
            "main_still": still,
            "recording": bool(meta.get("recording")),
            "sources": sources,
            "files": files,
            "duration": self._duration(meta),
            "file_count": len(files),
            "size": sum(item["size"] for item in files),
            "rolls": rolls,
            "wins": wins,
            "food_dispensed": food,
        }

    def _duration(self, meta: dict) -> float:
        ended = float(meta.get("ended") or 0.0)
        start = float(meta.get("video_start") or meta.get("audio_start") or 0.0)
        if ended > 0 and start > 0 and ended >= start:
            return ended - start
        created = _parse_time(meta.get("created"))
        updated = _parse_time(meta.get("updated"))
        if created is not None and updated is not None and updated >= created:
            return (updated - created).total_seconds()
        return 0.0

    def _play_stats(self, path: Path, meta: dict, created: str, updated: str) -> tuple[int, int, int]:
        name = track_file(path, meta, "logs") or LOGS_NAME
        logs = path / name
        if not logs.is_file():
            return 0, 0, 0
        start = _parse_time(created)
        stop = _parse_time(updated)
        rolls = wins = food = 0
        try:
            lines = logs.read_text(encoding="utf-8").splitlines()
        except OSError:
            return 0, 0, 0
        for line in lines:
            text = line.strip()
            if not text:
                continue
            try:
                event = json.loads(text)
            except json.JSONDecodeError:
                continue
            if not isinstance(event, dict):
                continue
            stamp = _parse_time(event.get("timestamp"))
            if stamp is not None and start is not None and stamp < start:
                continue
            if stamp is not None and stop is not None and stamp > stop:
                continue
            kind = str(event.get("event_type") or "")
            if kind in {"round_win", "round_lose"}:
                rolls += 1
                if kind == "round_win":
                    wins += 1
            foods = event.get("foods_dispensed")
            if isinstance(foods, list):
                food += len(foods)
            elif isinstance(foods, (int, float)):
                food += int(foods)
        return rolls, wins, food

    def _gaps_for(self, folder: Optional[Path]) -> list[str]:
        gaps = []
        if folder is None or not (folder / SPEAKER_NAME).is_file():
            gaps.append("speaker")
        if folder is None or not (folder / SCREEN_NAME).is_file():
            gaps.append("screen")
        return gaps

    def _meta_dict(self, created: str, updated: str, recording: bool, folder: Optional[Path] = None) -> dict:
        files = {
            "camera": CAMERA_NAME,
            "mic": MIC_NAME,
            "logs": LOGS_NAME,
            "still": STILL_NAME,
        }
        if folder is not None and (folder / SPEAKER_NAME).is_file():
            files["speaker"] = SPEAKER_NAME
            files["speaker_cues"] = SPEAKER_CUES_NAME
        if folder is not None and (folder / SCREEN_NAME).is_file():
            files["screen"] = SCREEN_NAME
            if (folder / SCREEN_STILL_NAME).is_file():
                files["screen_still"] = SCREEN_STILL_NAME
        extras = []
        for extra in self._extras.values():
            if folder is None or not extra.still:
                continue
            files[extra.key] = extra.video_name
            files[f"{extra.key}_still"] = extra.still_name
            extras.append(
                {"id": extra.camera_id, "key": extra.key, "name": extra.name, "fps": extra.fps, "start": extra.start}
            )
        view = {}
        main_still = STILL_NAME
        if self._default_view:
            view["default_view"] = self._default_view
            key = "screen" if self._default_view == "display" else ""
            extra = self._extras.get(self._default_view)
            if extra is not None:
                key = extra.key
            # A view that recorded nothing leaves the main camera in place.
            if key and key in files and f"{key}_still" in files:
                view["main_view"] = key
                main_still = files[f"{key}_still"]
        return {
            "created": created,
            "updated": updated,
            "main_still": main_still,
            **view,
            "files": files,
            "extra_cameras": extras,
            "video_start": self._video_start,
            "audio_start": self._audio_start,
            "speaker_start": self._speaker_start,
            "screen_start": self._screen_start,
            "ended": self._ended,
            "sample_rate": self.sample_rate,
            "channels": self.channels,
            "sample_width": self.sample_width,
            "speaker_sample_rate": SPEAKER_RATE,
            "speaker_channels": SPEAKER_CHANNELS,
            "speaker_sample_width": SPEAKER_WIDTH,
            "fps": self.fps,
            "gaps": self._gaps_for(folder),
            "recording": recording,
        }

    def _read_meta(self, folder: Path) -> dict:
        path = folder / META_NAME
        if not path.is_file():
            return {}
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            return {}
        return data if isinstance(data, dict) else {}

    def _write_meta(self, folder: Path, meta: dict) -> None:
        path = folder / META_NAME
        path.write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")
