"""Generated PCM microphone for Windows tests without a USB mic."""

from __future__ import annotations

import time
from typing import Iterator, Optional


class MockMic:
    """Yield silent 16-bit mono PCM chunks. Game sounds are mixed in by live view."""

    def __init__(
        self,
        sample_rate: int = 16000,
        chunk_ms: int = 40,
        frequency: float = 440.0,
        config: Optional[dict] = None,
    ):
        cfg = config or {}
        self.sample_rate = int(cfg.get("mic_sample_rate", sample_rate))
        self.chunk_ms = int(cfg.get("mic_chunk_ms", chunk_ms))
        self.frequency = float(cfg.get("mic_tone_hz", frequency))
        self.channels = 1
        self.sample_width = 2
        self.last_timestamp = 0.0
        self._closed = False
        self._sample_index = 0

    def chunks(self) -> Iterator[bytes]:
        samples_per_chunk = max(int(self.sample_rate * self.chunk_ms / 1000), 1)
        interval = samples_per_chunk / float(self.sample_rate)
        while not self._closed:
            started = time.time()
            payload = self._render_chunk(samples_per_chunk, started)
            self.last_timestamp = started
            yield payload
            elapsed = time.time() - started
            remaining = interval - elapsed
            if remaining > 0 and not self._closed:
                time.sleep(remaining)

    def close(self) -> None:
        self._closed = True

    def _render_chunk(self, sample_count: int, timestamp: float) -> bytes:
        self._sample_index += sample_count
        return b"\x00\x00" * sample_count
