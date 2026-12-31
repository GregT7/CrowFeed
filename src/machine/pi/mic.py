"""USB microphone capture for the Pi. NewTH USB mic through the OTG hub."""

from __future__ import annotations

import time
from typing import Iterator, Optional


class PiMic:
    """ALSA USB mic via sounddevice, with a pyaudio fallback."""

    def __init__(
        self,
        sample_rate: int = 16000,
        chunk_ms: int = 40,
        config: Optional[dict] = None,
    ):
        cfg = config or {}
        self.sample_rate = int(cfg.get("mic_sample_rate", sample_rate))
        self.chunk_ms = int(cfg.get("mic_chunk_ms", chunk_ms))
        self.channels = 1
        self.sample_width = 2
        self.last_timestamp = 0.0
        self._closed = False
        self._backend = None
        self._stream = None
        self._pyaudio = None
        self._chunk_samples = max(int(self.sample_rate * self.chunk_ms / 1000), 1)
        self._open()

    def chunks(self) -> Iterator[bytes]:
        while not self._closed:
            started = time.time()
            payload = self._read_chunk()
            self.last_timestamp = started
            if payload:
                yield payload

    def close(self) -> None:
        self._closed = True
        stream = self._stream
        self._stream = None
        if stream is not None:
            try:
                if self._backend == "sounddevice":
                    stream.stop()
                    stream.close()
                else:
                    stream.stop_stream()
                    stream.close()
            except Exception:
                pass
        if self._pyaudio is not None:
            try:
                self._pyaudio.terminate()
            except Exception:
                pass
            self._pyaudio = None

    def _open(self) -> None:
        errors = []
        try:
            self._open_sounddevice()
            return
        except Exception as exc:
            errors.append(f"sounddevice: {exc}")
        try:
            self._open_pyaudio()
            return
        except Exception as exc:
            errors.append(f"pyaudio: {exc}")
        raise RuntimeError("USB mic open failed (" + "; ".join(errors) + ")")

    def _open_sounddevice(self) -> None:
        import sounddevice as sd

        device = _pick_input_device_sounddevice(sd)
        last_error = None
        for rate in _candidate_rates(sd, device, self.sample_rate):
            try:
                sd.check_input_settings(
                    device=device,
                    channels=self.channels,
                    dtype="int16",
                    samplerate=rate,
                )
            except Exception as exc:
                last_error = exc
                continue
            chunk_samples = max(int(rate * self.chunk_ms / 1000), 1)
            stream = None
            try:
                stream = sd.RawInputStream(
                    samplerate=rate,
                    channels=self.channels,
                    dtype="int16",
                    blocksize=chunk_samples,
                    device=device,
                )
                stream.start()
            except Exception as exc:
                last_error = exc
                if stream is not None:
                    try:
                        stream.close()
                    except Exception:
                        pass
                continue
            self.sample_rate = rate
            self._chunk_samples = chunk_samples
            self._stream = stream
            self._backend = "sounddevice"
            return
        raise last_error or RuntimeError("USB mic sample rate not supported")

    def _open_pyaudio(self) -> None:
        import pyaudio

        audio = pyaudio.PyAudio()
        device_index = _pick_input_device_pyaudio(audio, pyaudio)
        stream = audio.open(
            format=pyaudio.paInt16,
            channels=self.channels,
            rate=self.sample_rate,
            input=True,
            input_device_index=device_index,
            frames_per_buffer=self._chunk_samples,
        )
        self._pyaudio = audio
        self._stream = stream
        self._backend = "pyaudio"

    def _read_chunk(self) -> bytes:
        stream = self._stream
        if stream is None:
            return b""
        nbytes = self._chunk_samples * self.channels * self.sample_width
        try:
            if self._backend == "sounddevice":
                data, _overflowed = stream.read(self._chunk_samples)
                return bytes(data)
            return stream.read(self._chunk_samples, exception_on_overflow=False)
        except Exception:
            if self._closed:
                return b""
            time.sleep(0.01)
            return b"\x00" * nbytes


def _candidate_rates(sd, device, requested: int) -> list[int]:
    """Keep the requested rate first, then rates this USB device can open."""
    rates = [int(requested)]
    try:
        info = sd.query_devices(device)
        default = int(round(float(info.get("default_samplerate") or 0)))
        if default > 0:
            rates.append(default)
    except Exception:
        pass
    rates.extend((48000, 44100, 16000))
    unique: list[int] = []
    for rate in rates:
        if rate > 0 and rate not in unique:
            unique.append(rate)
    return unique


def _name_looks_like_usb_mic(name: str) -> bool:
    lowered = name.lower()
    tokens = ("usb", "newth", "mic", "microphone")
    return any(token in lowered for token in tokens)


def _pick_input_device_sounddevice(sd) -> Optional[int]:
    try:
        devices = sd.query_devices()
    except Exception:
        return None
    fallback = None
    for index, device in enumerate(devices):
        if int(device.get("max_input_channels", 0)) <= 0:
            continue
        if fallback is None:
            fallback = index
        if _name_looks_like_usb_mic(str(device.get("name", ""))):
            return index
    return fallback


def _pick_input_device_pyaudio(audio, pyaudio) -> Optional[int]:
    fallback = None
    try:
        count = audio.get_device_count()
    except Exception:
        return None
    for index in range(count):
        try:
            info = audio.get_device_info_by_index(index)
        except Exception:
            continue
        if int(info.get("maxInputChannels", 0)) <= 0:
            continue
        if fallback is None:
            fallback = index
        if _name_looks_like_usb_mic(str(info.get("name", ""))):
            return index
    if fallback is not None:
        return fallback
    try:
        return int(audio.get_default_input_device_info()["index"])
    except Exception:
        return None
