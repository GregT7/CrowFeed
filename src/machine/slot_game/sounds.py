"""Builds the ticking sound of a spin. The devices in pi/ and test/mocks/ play it."""

from __future__ import annotations

import tempfile
from functools import lru_cache
import wave
from pathlib import Path
from typing import Sequence

from assets import cue_path


@lru_cache(maxsize=None)
def cue_seconds(cue: str) -> float:
    """How long a cue plays."""
    try:
        with wave.open(str(cue_path(cue)), "rb") as source:
            return source.getnframes() / source.getframerate()
    except (OSError, ValueError, wave.Error):
        return 0.0


def render_ticks(times: Sequence[float]) -> Path:
    """Write one WAV with the spin tick at each time, in seconds.

    One track keeps the beat exact. Starting a sound per tick would add jitter,
    and on the Pi a new aplay process each time.
    """
    with wave.open(str(cue_path("spin")), "rb") as source:
        params = source.getparams()
        tick = source.readframes(source.getnframes())
    width = params.sampwidth * params.nchannels
    end = max(times, default=0.0)
    track = bytearray(int((end + 0.1) * params.framerate) * width)
    for at in times:
        start = int(at * params.framerate) * width
        track[start : start + len(tick)] = tick
    path = Path(tempfile.gettempdir()) / "crowfeed_spin_ticks.wav"
    with wave.open(str(path), "wb") as target:
        target.setparams(params)
        target.writeframes(bytes(track))
    return path
