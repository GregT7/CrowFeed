#!/usr/bin/env python3
"""Audio bench test: distinct WAV cues, and the mock speaker plays each one."""

from __future__ import annotations

import hashlib
import os
import struct
import sys
import wave
from pathlib import Path

os.environ.setdefault("SDL_AUDIODRIVER", "dummy")

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from slot_game import timeline  # noqa: E402
import generate_assets  # noqa: E402
from assets import AUDIO_CUES, cue_path, ensure_assets  # noqa: E402
from mocks.audio import MockAudio  # noqa: E402


def _fail(message: str) -> None:
    print(f"FAIL: {message}")
    raise SystemExit(1)


def _check_timed_cues() -> None:
    """The saved sounds match the timeline that the animations are drawn from."""
    limits = {"start": timeline.START_S, "count": timeline.COUNT_STEP_S, "end": timeline.END_S}
    for cue in generate_assets.TIMED_CUES:
        with wave.open(str(cue_path(cue)), "rb") as handle:
            count = handle.getnframes()
            saved = struct.unpack(f"<{count}h", handle.readframes(count))
            seconds = count / handle.getframerate()
        built = generate_assets.CUE_BUILDERS[cue]()
        # Another machine's math library may round a sample differently.
        if len(saved) != len(built) or any(abs(a - b) > 2 for a, b in zip(saved, built)):
            _fail(f"{cue}.wav is out of date; run python src/machine/generate_assets.py --timed")
        if seconds > limits[cue] + 0.001:
            _fail(f"{cue} sound lasts {seconds:.2f}s, longer than its {limits[cue]:.2f}s on screen")


def main() -> int:
    ensure_assets()
    _check_timed_cues()
    hashes = {}
    sizes = {}
    for cue in AUDIO_CUES:
        path = cue_path(cue)
        if not path.is_file():
            _fail(f"missing WAV for cue {cue}: {path}")
        data = path.read_bytes()
        if len(data) < 44:
            _fail(f"WAV for {cue} is too small to be a valid file")
        hashes[cue] = hashlib.sha256(data).hexdigest()
        sizes[cue] = len(data)

    if len(set(hashes.values())) != len(AUDIO_CUES):
        _fail(f"WAV cues are not distinct by hash: {hashes}")
    if len(set(sizes.values())) != len(AUDIO_CUES) and len(set(hashes.values())) != len(AUDIO_CUES):
        _fail(f"WAV cues are not distinct by size or hash: sizes={sizes}")

    audio = MockAudio()
    try:
        for cue in AUDIO_CUES:
            try:
                audio.play(cue)
            except Exception as exc:
                _fail(f"play({cue!r}) failed on mock backend: {exc}")
        audio.stop()
        audio.stop("spin")

        mixer = audio._pygame.mixer
        audio.play_ticks([0.5, 1.0, 2.0])
        if not mixer.get_busy():
            _fail("spin cue is not playing, so mute cannot be checked")
        audio.set_muted(True)
        audio.play("win")
        if mixer.get_busy():
            _fail("sound still playing after mute")
        audio.set_muted(False)
        audio.play("win")
        if not mixer.get_busy():
            _fail("no sound after unmute")
        if not MockAudio({"mute": True}).muted:
            _fail("mute setting in config was ignored")
    finally:
        closer = getattr(audio, "close", None)
        if callable(closer):
            closer()

    print("PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
