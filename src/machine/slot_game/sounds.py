"""Builds the ticking sound of a spin. The devices in pi/ and test/mocks/ play it."""

from __future__ import annotations

import tempfile
import wave
from pathlib import Path
from typing import Sequence

from assets import cue_path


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
