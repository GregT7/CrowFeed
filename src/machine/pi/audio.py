"""Raspberry Pi I2S audio for the MAX98357A amplifier on GPIO 18/19/21.

The Pi needs an I2S overlay before this backend can reach the amp. This
module does not edit OS config. Typical Raspberry Pi OS settings:

    # /boot/firmware/config.txt  (Bookworm) or /boot/config.txt
    dtparam=i2s=on
    dtoverlay=max98357a
    # alternative overlay used on some images:
    # dtoverlay=hifiberry-dac

Wiring (common ground with the Pi):
    GPIO 18  -> BCLK
    GPIO 19  -> LRCLK / LRC
    GPIO 21  -> DIN
    5V / GND -> MAX98357A VIN / GND
    speaker  -> amp + / -

Playback uses ALSA. The I2S card is usually hw:1,0 or plughw:1,0 after the
overlay is enabled. Override with config audio_device if the card index differs.
"""

from __future__ import annotations

import shutil
import subprocess
import threading
import time
from typing import Optional

from assets import AUDIO_CUES, cue_path, ensure_assets
from slot_game.sounds import render_ticks


class PiAudio:
    """ALSA/I2S cue player for the MAX98357A path."""

    def __init__(self, config: Optional[dict] = None):
        ensure_assets()
        self.config = config or {}
        self.device = (
            self.config.get("audio_device")
            or (self.config.get("audio") or {}).get("device")
            or "plughw:1,0"
        )
        self.muted = bool(self.config.get("mute", False))
        self.volume = 1.0
        self._closed = False
        self._procs: dict[str, subprocess.Popen] = {}
        self._mixer_ready = False
        self._sounds = {}
        self._ticks = None
        self._pygame = None
        self.last_played: list[str] = []
        self._play_listeners = []
        self._play_lock = threading.Lock()
        self._init_mixer()

    def add_play_listener(self, callback) -> None:
        with self._play_lock:
            self._play_listeners.append(callback)

    def remove_play_listener(self, callback) -> None:
        with self._play_lock:
            if callback in self._play_listeners:
                self._play_listeners.remove(callback)

    def _notify_play(self, cue: str, path) -> None:
        timestamp = time.time()
        with self._play_lock:
            listeners = list(self._play_listeners)
        for callback in listeners:
            try:
                callback(cue, str(path), timestamp)
            except Exception:
                pass

    def _init_mixer(self) -> None:
        try:
            import pygame
        except ImportError:
            return
        self._pygame = pygame
        try:
            if not pygame.get_init():
                pygame.init()
            if not pygame.mixer.get_init():
                pygame.mixer.init(frequency=44100, size=-16, channels=1, buffer=512)
            self._mixer_ready = bool(pygame.mixer.get_init())
            if self._mixer_ready:
                for cue in AUDIO_CUES:
                    self._sounds[cue] = pygame.mixer.Sound(str(cue_path(cue)))
        except Exception:
            self._mixer_ready = False

    def set_muted(self, muted: bool) -> None:
        self.muted = bool(muted)
        if self.muted:
            self.stop()

    def set_volume(self, volume: float) -> None:
        self.volume = max(0.0, min(1.0, float(volume)))
        if self._mixer_ready:
            for sound in self._sounds.values():
                try:
                    sound.set_volume(self.volume)
                except Exception:
                    pass

    def play(self, cue: str) -> None:
        if cue not in AUDIO_CUES:
            raise ValueError(f"Unknown audio cue: {cue!r}. Expected one of {AUDIO_CUES}.")
        path = cue_path(cue)
        if not path.is_file():
            raise FileNotFoundError(f"Missing audio asset: {path}")
        self.last_played.append(cue)
        if self._closed:
            return
        if not self.muted:
            self._start(cue, path, self._sounds.get(cue))
        self._notify_play(cue, path)

    def play_ticks(self, times) -> None:
        """Play the spin tick at each time, in seconds from now."""
        self.last_played.append("spin")
        if self._closed:
            return
        times = tuple(times)
        if self._ticks is None or self._ticks[0] != times:
            path = render_ticks(times)
            sound = self._pygame.mixer.Sound(str(path)) if self._mixer_ready else None
            self._ticks = (times, path, sound)
        if not self.muted:
            self._start("spin", *self._ticks[1:])
        self._notify_play("spin", self._ticks[1])

    def _start(self, cue: str, path, sound) -> None:
        self.stop(cue)
        aplay = shutil.which("aplay")
        if aplay:
            proc = subprocess.Popen(
                [aplay, "-q", "-D", str(self.device), str(path)],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            self._procs[cue] = proc
            return
        if self._mixer_ready and sound is not None:
            sound.play()
            return
        raise RuntimeError(
            "Pi audio needs ALSA aplay or pygame.mixer, plus the I2S overlay "
            "for MAX98357A on GPIO 18/19/21. See src/machine/pi/audio.py."
        )

    def stop(self, cue: Optional[str] = None) -> None:
        targets = [cue] if cue is not None else list(self._procs)
        for name in targets:
            proc = self._procs.pop(name, None)
            if proc is not None and proc.poll() is None:
                proc.terminate()
        if self._mixer_ready and self._pygame is not None:
            if cue is None:
                self._pygame.mixer.stop()
            elif cue in self._sounds:
                self._sounds[cue].stop()
                if cue == "spin" and self._ticks is not None:
                    self._ticks[2].stop()

    def close(self) -> None:
        if self._closed:
            return
        self.stop(None)
        self._closed = True
        if self._mixer_ready and self._pygame is not None and self._pygame.mixer.get_init():
            self._pygame.mixer.quit()
            self._mixer_ready = False
