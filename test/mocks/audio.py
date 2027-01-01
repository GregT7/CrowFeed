"""Mock audio playback for Windows bench runs. Speakers are optional."""

from __future__ import annotations

import os
import sys
import threading
import time
from typing import Optional

from assets import AUDIO_CUES, cue_path, ensure_assets
from slot_game.sounds import render_ticks


class MockAudio:
    """Play WAV cues with pygame.mixer, falling back to winsound on Windows.

    play() is callable even when no speakers are present. Missing mixer init
    switches to a silent/file-only path so tests can still invoke every cue.
    """

    def __init__(self, config: Optional[dict] = None):
        ensure_assets()
        self.config = config or {}
        self.muted = bool(self.config.get("mute", False))
        self.volume = 1.0
        self._closed = False
        self._mixer_ready = False
        self._sounds = {}
        self._channels = {}
        self._ticks = None
        self.last_played: list[str] = []
        self._pygame = None
        self._play_listeners = []
        self._play_lock = threading.Lock()
        self._init_backend()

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

    def _init_backend(self) -> None:
        try:
            import pygame
        except ImportError:
            pygame = None
        self._pygame = pygame
        if pygame is not None:
            try:
                if os.environ.get("SDL_AUDIODRIVER", "").strip() == "":
                    # Prefer a real device; dummy is used automatically if init fails.
                    pass
                if not pygame.get_init():
                    pygame.init()
                if not pygame.mixer.get_init():
                    pygame.mixer.init(frequency=44100, size=-16, channels=1, buffer=512)
                self._mixer_ready = bool(pygame.mixer.get_init())
            except Exception:
                try:
                    os.environ["SDL_AUDIODRIVER"] = "dummy"
                    if pygame.mixer.get_init():
                        pygame.mixer.quit()
                    pygame.mixer.init(frequency=44100, size=-16, channels=1, buffer=512)
                    self._mixer_ready = bool(pygame.mixer.get_init())
                except Exception:
                    self._mixer_ready = False
        if self._mixer_ready and self._pygame is not None:
            for cue in AUDIO_CUES:
                path = cue_path(cue)
                self._sounds[cue] = self._pygame.mixer.Sound(str(path))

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
        if self._mixer_ready and sound is not None:
            self._channels[cue] = sound.play()
            return
        if sys.platform.startswith("win"):
            try:
                import winsound

                flags = winsound.SND_FILENAME | winsound.SND_ASYNC | winsound.SND_NODEFAULT
                winsound.PlaySound(str(path), flags)
                return
            except Exception:
                return
        # Headless / no device: the call succeeded as a file-backed cue.

    def stop(self, cue: Optional[str] = None) -> None:
        if self._mixer_ready and self._pygame is not None:
            if cue is None:
                self._pygame.mixer.stop()
                self._channels.clear()
                return
            channel = self._channels.pop(cue, None)
            if channel is not None:
                channel.stop()
            elif cue in self._sounds:
                self._sounds[cue].stop()
            return
        if sys.platform.startswith("win"):
            try:
                import winsound

                winsound.PlaySound(None, winsound.SND_PURGE)
            except Exception:
                return

    def close(self) -> None:
        if self._closed:
            return
        self.stop(None)
        self._closed = True
        if self._mixer_ready and self._pygame is not None and self._pygame.mixer.get_init():
            self._pygame.mixer.quit()
            self._mixer_ready = False
