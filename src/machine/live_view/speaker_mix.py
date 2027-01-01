"""Mix tapped speaker cue WAVs onto one timeline. No second sound card."""

from __future__ import annotations

import threading
import wave
from pathlib import Path

import numpy as np

SPEAKER_RATE = 44100
SPEAKER_CHANNELS = 1
SPEAKER_WIDTH = 2


def read_wav_pcm(path) -> tuple[bytes, int, int, int]:
    """PCM bytes plus sample rate, channels, and sample width."""
    with wave.open(str(path), "rb") as handle:
        channels = int(handle.getnchannels())
        width = int(handle.getsampwidth())
        rate = int(handle.getframerate())
        pcm = handle.readframes(handle.getnframes())
    return pcm, rate, channels, width


def wav_duration(pcm: bytes, sample_rate: int, channels: int, sample_width: int) -> float:
    frame = max(int(channels) * int(sample_width), 1)
    if sample_rate <= 0 or not pcm:
        return 0.0
    return (len(pcm) / frame) / float(sample_rate)


def _to_mono_s16(pcm: bytes, channels: int, sample_width: int) -> np.ndarray:
    if not pcm or sample_width != 2:
        return np.zeros(0, dtype=np.int16)
    samples = np.frombuffer(pcm, dtype="<i2")
    channels = max(int(channels), 1)
    if channels == 1:
        return samples.astype(np.int16, copy=False)
    usable = (len(samples) // channels) * channels
    framed = samples[:usable].reshape(-1, channels).astype(np.int32)
    return np.clip(framed.mean(axis=1), -32768, 32767).astype(np.int16)


def _resample(samples: np.ndarray, src_rate: int, dst_rate: int) -> np.ndarray:
    if samples.size == 0 or src_rate <= 0 or src_rate == dst_rate:
        return samples
    duration = samples.size / float(src_rate)
    new_len = max(int(round(duration * dst_rate)), 1)
    old_x = np.linspace(0.0, 1.0, samples.size, endpoint=False)
    new_x = np.linspace(0.0, 1.0, new_len, endpoint=False)
    mixed = np.interp(new_x, old_x, samples.astype(np.float32))
    return np.clip(np.rint(mixed), -32768, 32767).astype(np.int16)


def mix_cues(
    cues: list[dict],
    start: float,
    end: float,
    sample_rate: int = SPEAKER_RATE,
) -> bytes:
    """Place each cue at timestamp - start and pad silence to `end`."""
    rate = max(int(sample_rate), 1)
    duration = max(float(end) - float(start), 0.0)
    frames = max(int(round(duration * rate)), 1)
    timeline = np.zeros(frames, dtype=np.int32)
    origin = float(start)
    for cue in cues:
        pcm = cue.get("pcm") or b""
        src_rate = int(cue.get("sample_rate") or rate)
        channels = int(cue.get("channels") or 1)
        width = int(cue.get("sample_width") or 2)
        samples = _resample(_to_mono_s16(pcm, channels, width), src_rate, rate)
        if samples.size == 0:
            continue
        offset = int(round((float(cue.get("timestamp") or origin) - origin) * rate))
        if offset >= frames:
            continue
        begin = max(offset, 0)
        skip = begin - offset
        chunk = samples[skip:]
        stop = min(begin + chunk.size, frames)
        if stop <= begin:
            continue
        timeline[begin:stop] += chunk[: stop - begin].astype(np.int32)
    clipped = np.clip(timeline, -32768, 32767).astype("<i2")
    return clipped.tobytes()


class LiveMix:
    """Hold speaker cues and mix them into the next live microphone chunks."""

    def __init__(self, sample_rate: int):
        self.sample_rate = max(int(sample_rate), 1)
        self._lock = threading.Lock()
        self._pending = np.zeros(0, dtype=np.int32)

    def add_wav(self, path) -> None:
        pcm, rate, channels, width = read_wav_pcm(path)
        samples = _resample(_to_mono_s16(pcm, channels, width), rate, self.sample_rate)
        if samples.size == 0:
            return
        with self._lock:
            if samples.size > self._pending.size:
                self._pending = np.pad(self._pending, (0, samples.size - self._pending.size))
            self._pending[: samples.size] += samples.astype(np.int32)

    def take(self, count: int) -> bytes:
        """Speaker samples for the next chunk, padded with silence."""
        count = max(int(count), 0)
        with self._lock:
            extra = self._pending[:count]
            self._pending = self._pending[count:]
        if extra.size < count:
            extra = np.pad(extra, (0, count - extra.size))
        return np.clip(extra, -32768, 32767).astype("<i2").tobytes()

    def mix(self, chunk: bytes) -> bytes:
        mic = np.frombuffer(chunk, dtype="<i2").astype(np.int32)
        extra = np.frombuffer(self.take(mic.size), dtype="<i2").astype(np.int32)
        mixed = np.clip(mic + extra, -32768, 32767).astype("<i2")
        return mixed.tobytes()


def cue_record(cue: str, path, timestamp: float) -> dict:
    """Read a cue WAV now so a later temp-file overwrite cannot change it."""
    pcm, rate, channels, width = read_wav_pcm(path)
    return {
        "cue": str(cue),
        "path": str(Path(path)),
        "timestamp": float(timestamp),
        "pcm": pcm,
        "sample_rate": rate,
        "channels": channels,
        "sample_width": width,
        "duration": wav_duration(pcm, rate, channels, width),
    }
