"""Picks the real Pi devices or the mocks. No other file in src/ knows about the mocks."""

from __future__ import annotations

import sys
from pathlib import Path
from types import SimpleNamespace

from config import REPO_ROOT

TEST_DIR = REPO_ROOT / "test"


def is_raspberry_pi() -> bool:
    try:
        model = Path("/proc/device-tree/model").read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return False
    return "raspberry pi" in model.lower()


def wants_mocks(config: dict) -> bool:
    """Follow config `backend`: mock, pi, or auto (mocks unless this is a Raspberry Pi)."""
    backend = str(config.get("backend", "auto")).strip().lower()
    if backend in {"mock", "windows", "dev"}:
        return True
    if backend in {"pi", "raspberry", "hardware"}:
        return False
    return not is_raspberry_pi()


def create_hardware(config: dict, mock: bool) -> SimpleNamespace:
    """Open the button, servo, display, audio, camera and mic, plus the window key handler."""
    return _mock_devices(config) if mock else _pi_devices(config)


def _pi_devices(config: dict) -> SimpleNamespace:
    from pi.audio import PiAudio
    from pi.button_servo import PiButton, PiServoBank, servo_gpio_map
    from pi.camera import PiCamera
    from pi.display import PiDisplay
    from pi.keys import PiKeys
    from pi.mic import PiMic
    from pi.usb_camera import UsbCamera

    csi = PiCamera(config=config)
    usb = UsbCamera(config=config)
    display = PiDisplay(config)
    button = PiButton(
        gpio=int(config.get("button_gpio", 17)),
        debounce_ms=int(config.get("debounce_ms", 50)),
    )
    audio = PiAudio(config)
    return SimpleNamespace(
        button=button,
        servo=PiServoBank(gpio_by_food=servo_gpio_map(config)),
        display=display,
        audio=audio,
        camera=csi,
        cameras=[csi, usb],
        mic=PiMic(config=config),
        keys=PiKeys(display, button, audio),
    )


def _mock_devices(config: dict) -> SimpleNamespace:
    if not (TEST_DIR / "mocks").is_dir():
        raise SystemExit(f"Mock mode needs the mock devices, but {TEST_DIR / 'mocks'} is missing.")
    if str(TEST_DIR) not in sys.path:
        sys.path.append(str(TEST_DIR))
    from mocks.audio import MockAudio
    from mocks.button_servo import MockButton, MockServo
    from mocks.camera import MockCamera
    from mocks.display import MockDisplay
    from mocks.keys import MockKeys
    from mocks.mic import MockMic

    button = MockButton(debounce_ms=int(config.get("debounce_ms", 50)))
    display = MockDisplay(config)
    audio = MockAudio(config)
    csi = MockCamera(config=config, camera_id="csi", name="CSI camera")
    usb = MockCamera(
        config=config,
        camera_id="usb",
        name="USB camera",
        fill=(70, 140, 210),
        background=(22, 18, 32),
        shape="rectangle",
    )
    return SimpleNamespace(
        button=button,
        servo=MockServo(),
        display=display,
        audio=audio,
        camera=csi,
        cameras=[csi, usb],
        mic=MockMic(config=config),
        keys=MockKeys(button, display, audio),
    )
