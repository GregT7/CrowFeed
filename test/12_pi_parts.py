"""Pi part checker: test one hardware part at a time.

Unlike 11_pi_smoke.py, this script opens a single device, exercises it, and
closes it before the next part. It moves each hopper-gate servo, or the
bank one food at a time, and waits for a real arcade-button press. Off-Pi
it skips unless --mock is set.

This is developer bring-up, not an MVP test in spec/test.md.
"""

from __future__ import annotations

import argparse
import shutil
import struct
import subprocess
import sys
import time
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MACHINE = ROOT / "src" / "machine"
TEST_DIR = ROOT / "test"
LOG_DIR = ROOT / "logs"
CAMERA_JPEG = LOG_DIR / "part_check_camera.jpg"
MIC_WAV = LOG_DIR / "part_check_mic.wav"

sys.path.insert(0, str(MACHINE))

from assets import cue_path, ensure_assets  # noqa: E402
from config import load_config  # noqa: E402
from hardware import is_raspberry_pi  # noqa: E402
from pi.button_servo import servo_gpio_map  # noqa: E402

PARTS = ("display", "speaker", "button", "camera", "mic", "servo")
PART_ALIASES = {"audio": "speaker"}

IDLE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["mealworms", "peanuts", "blueberries"],
    ["grapes", "mealworms", "peanuts"],
]
IDLE_STOCK = {"peanuts": 10, "blueberries": 10, "grapes": 10, "mealworms": 10}
WIN_GRID = [
    ["blueberries", "grapes", "mealworms"],
    ["peanuts", "peanuts", "peanuts"],
    ["grapes", "mealworms", "blueberries"],
]
WIN_LINES = [
    {"kind": "row", "index": 1, "food": "peanuts", "cells": [[1, 0], [1, 1], [1, 2]]},
]
LOSE_GRID = [
    ["peanuts", "blueberries", "grapes"],
    ["blueberries", "grapes", "peanuts"],
    ["grapes", "peanuts", "mealworms"],
]


class DeviceBag:
    """Track the device that is currently open so Ctrl+C can close it."""

    def __init__(self) -> None:
        self._open: list[object] = []

    def track(self, device: object) -> object:
        self._open.append(device)
        return device

    def close_all(self) -> None:
        while self._open:
            device = self._open.pop()
            closer = getattr(device, "close", None)
            if callable(closer):
                try:
                    closer()
                except Exception as exc:
                    print(f"close failed: {exc}")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Check CrowFeed Pi parts one at a time.",
    )
    parser.add_argument(
        "--part",
        choices=(*PARTS, *PART_ALIASES),
        help="Retest one part. Default: display, speaker, button, camera, mic, servo.",
    )
    parser.add_argument(
        "--mock",
        action="store_true",
        help="Use the mock devices in test/mocks. Lets this PC dry-run the checker.",
    )
    parser.add_argument(
        "--yes",
        action="store_true",
        help="Auto-answer operator prompts with yes. Needed for an unattended dry-run.",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=30.0,
        metavar="SECONDS",
        help="How long to wait for the arcade-button press. Default: 30.",
    )
    parser.add_argument(
        "--db",
        default=None,
        help="SQLite database holding the settings. Default: data/crowfeed.sqlite.",
    )
    return parser.parse_args(argv)


def ensure_mock_path() -> None:
    mocks = TEST_DIR / "mocks"
    if not mocks.is_dir():
        raise SystemExit(f"Mock mode needs the mock devices, but {mocks} is missing.")
    if str(TEST_DIR) not in sys.path:
        sys.path.append(str(TEST_DIR))


def open_display(config: dict, mock: bool):
    if mock:
        ensure_mock_path()
        from mocks.display import MockDisplay

        return MockDisplay(config)
    from pi.display import PiDisplay

    return PiDisplay(config)


def open_audio(config: dict, mock: bool):
    if mock:
        ensure_mock_path()
        from mocks.audio import MockAudio

        return MockAudio(config)
    from pi.audio import PiAudio

    return PiAudio(config)


def open_button(config: dict, mock: bool):
    debounce_ms = int(config.get("debounce_ms", 50))
    if mock:
        ensure_mock_path()
        from mocks.button_servo import MockButton

        return MockButton(debounce_ms=debounce_ms)
    from pi.button_servo import PiButton

    return PiButton(gpio=int(config.get("button_gpio", 17)), debounce_ms=debounce_ms)


def open_camera(config: dict, mock: bool):
    if mock:
        ensure_mock_path()
        from mocks.camera import MockCamera

        return MockCamera(config=config)
    from pi.camera import PiCamera

    return PiCamera(config=config)


def open_mic(config: dict, mock: bool):
    if mock:
        ensure_mock_path()
        from mocks.mic import MockMic

        return MockMic(config=config)
    from pi.mic import PiMic

    return PiMic(config=config)


def open_servo(config: dict, mock: bool):
    if mock:
        ensure_mock_path()
        from mocks.button_servo import MockServo

        return MockServo()
    from pi.button_servo import PiServoBank

    return PiServoBank(gpio_by_food=servo_gpio_map(config))


def hold(seconds: float) -> None:
    """Keep the pygame window alive while a state stays on screen."""
    deadline = time.monotonic() + max(0.0, seconds)
    while time.monotonic() < deadline:
        try:
            import pygame

            if pygame.display.get_init():
                pygame.event.pump()
        except Exception:
            pass
        time.sleep(0.05)


def wav_seconds(path: Path) -> float:
    with wave.open(str(path), "rb") as handle:
        rate = handle.getframerate()
        frames = handle.getnframes()
    if rate <= 0:
        return 0.5
    return frames / float(rate)


def pcm_peak(payload: bytes) -> int:
    usable = len(payload) - (len(payload) % 2)
    if usable < 2:
        return 0
    samples = struct.unpack("<" + "h" * (usable // 2), payload[:usable])
    return max(abs(sample) for sample in samples)


def capture_mic(mic, seconds: float) -> tuple[bytes, int]:
    chunks: list[bytes] = []
    deadline = time.monotonic() + max(0.05, seconds)
    stream = mic.chunks()
    while time.monotonic() < deadline:
        chunk = next(stream)
        if chunk:
            chunks.append(chunk)
    payload = b"".join(chunks)
    return payload, pcm_peak(payload)


def write_wav(path: Path, payload: bytes, sample_rate: int, channels: int, sample_width: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(channels)
        handle.setsampwidth(sample_width)
        handle.setframerate(sample_rate)
        handle.writeframes(payload)


def play_wav(path: Path) -> None:
    """Play a WAV on the default output, which is the HDMI monitor on this Pi."""
    aplay = shutil.which("aplay")
    if aplay:
        subprocess.run([aplay, "-q", str(path)], check=False)
        return
    try:
        import pygame
    except ImportError:
        print(f"Could not play {path}: aplay and pygame are missing.")
        return
    if not pygame.mixer.get_init():
        pygame.mixer.init()
    sound = pygame.mixer.Sound(str(path))
    channel = sound.play()
    while channel is not None and channel.get_busy():
        time.sleep(0.05)


def wait_for_press(button, timeout: float) -> bool:
    deadline = time.monotonic() + max(0.0, timeout)
    while time.monotonic() < deadline:
        if button.poll_press():
            return True
        time.sleep(0.01)
    return False


def ask(question: str, auto_yes: bool) -> str:
    """Return pass, fail, or skip."""
    if auto_yes:
        print(f"{question} [auto yes]")
        return "pass"
    while True:
        try:
            answer = input(f"{question} [y/n/s] ").strip().lower()
        except EOFError:
            print("No answer: treating as fail. Re-run with --yes for an unattended dry-run.")
            return "fail"
        if answer in {"y", "yes"}:
            return "pass"
        if answer in {"n", "no"}:
            return "fail"
        if answer in {"s", "skip"}:
            return "skip"
        print("Please answer y, n, or s.")


def combine(*results: str) -> str:
    if "fail" in results:
        return "fail"
    if results and all(item == "skip" for item in results):
        return "skip"
    if "skip" in results and "pass" not in results:
        return "skip"
    return "pass"


def show_jpeg(path: Path, max_size: tuple[int, int] = (640, 480)) -> bool:
    """Show the camera photo in a normal window, so the terminal stays visible."""
    try:
        import pygame
    except ImportError:
        print("pygame is required to show the camera photo.")
        return False
    if not pygame.display.get_init():
        pygame.display.init()
    image = pygame.image.load(str(path))
    width, height = image.get_size()
    scale = min(max_size[0] / max(width, 1), max_size[1] / max(height, 1), 1.0)
    size = (max(1, int(width * scale)), max(1, int(height * scale)))
    if size != (width, height):
        image = pygame.transform.smoothscale(image, size)
    # Drop a fullscreen slot window first, or set_mode keeps that size.
    pygame.display.quit()
    pygame.display.init()
    screen = pygame.display.set_mode(size)
    pygame.display.set_caption("CrowFeed camera")
    pygame.mouse.set_visible(True)
    screen.blit(image, (0, 0))
    pygame.display.flip()
    pygame.event.pump()
    return True


def check_display(config: dict, mock: bool, auto_yes: bool, bag: DeviceBag, hold_s: float) -> str:
    print("\n=== display ===")
    print("Watch the HDMI panel. Idle, win, lose, and out-of-food should each appear.")
    display = bag.track(open_display(config, mock))
    try:
        display.set_rolls(10, 10)
        display.show_idle(IDLE_GRID, IDLE_STOCK, False)
        hold(hold_s)
        idle = ask("Is the idle 3x3 grid visible?", auto_yes)

        display.show_win(WIN_GRID, WIN_LINES)
        hold(hold_s)
        win = ask("Is the win screen visible, with the peanut row outlined?", auto_yes)

        display.show_lose(LOSE_GRID)
        hold(hold_s)
        lose = ask("Is the lose screen visible?", auto_yes)

        display.show_out_of_food(True)
        hold(hold_s)
        empty = ask("Is the out-of-food screen visible?", auto_yes)
        return combine(idle, win, lose, empty)
    finally:
        bag.close_all()


def check_speaker(config: dict, mock: bool, auto_yes: bool, bag: DeviceBag) -> str:
    print("\n=== speaker ===")
    ensure_assets()
    cue = "start"
    path = cue_path(cue)
    audio = bag.track(open_audio(config, mock))
    try:
        if bool(config.get("mute", False)) or getattr(audio, "muted", False):
            print("config mute is on, so the listen prompt is skipped.")
            audio.play(cue)
            return "pass"
        print(f"Playing the {cue} cue on the MAX98357A speaker. Wait until it finishes.")
        audio.play(cue)
        duration = wav_seconds(path)
        time.sleep(duration + 0.15)
        return ask("Did you hear the start cue from the speaker?", auto_yes)
    finally:
        bag.close_all()


def check_button(
    config: dict,
    mock: bool,
    auto_yes: bool,
    bag: DeviceBag,
    timeout: float,
) -> str:
    gpio = int(config.get("button_gpio", 17))
    print("\n=== button ===")
    print(f"Arcade button switch: GPIO {gpio} to GND, internal pull-up.")
    print("The button LED is on the separate 5V rail. Software cannot read that LED.")
    button = bag.track(open_button(config, mock))
    try:
        if mock and auto_yes and hasattr(button, "queue_press"):
            button.queue_press()
        print(f"Press the arcade button within {timeout:.0f} seconds.")
        if not wait_for_press(button, timeout):
            print("No button press detected before the timeout.")
            return "fail"
        print("Press detected.")
        if button.poll_press():
            print("A second poll still reported a press; the edge was not consumed.")
            return "fail"
        led = ask("Is the button LED lit?", auto_yes)
        return led
    finally:
        bag.close_all()


def check_camera(
    config: dict,
    mock: bool,
    auto_yes: bool,
    bag: DeviceBag,
    hold_s: float,
) -> str:
    print("\n=== camera ===")
    camera = bag.track(open_camera(config, mock))
    jpeg = b""
    try:
        jpeg = next(camera.frames())
    finally:
        bag.close_all()

    if not isinstance(jpeg, (bytes, bytearray)) or jpeg[:2] != b"\xff\xd8":
        print(f"Camera did not return a JPEG. First bytes: {jpeg[:8]!r}")
        return "fail"

    LOG_DIR.mkdir(parents=True, exist_ok=True)
    CAMERA_JPEG.write_bytes(jpeg)
    print(f"Saved camera JPEG to {CAMERA_JPEG}")

    try:
        if not show_jpeg(CAMERA_JPEG):
            return "fail"
        hold(hold_s)
        return ask("Does the camera photo in the window look right?", auto_yes)
    finally:
        try:
            import pygame

            if pygame.display.get_init():
                pygame.display.quit()
        except Exception:
            pass


def check_mic(config: dict, mock: bool, auto_yes: bool, bag: DeviceBag, seconds: float) -> str:
    print("\n=== mic ===")
    mic = bag.track(open_mic(config, mock))
    loud = b""
    sample_rate = 16000
    channels = 1
    sample_width = 2
    try:
        print(f"Listening for {seconds:.1f} seconds. Stay quiet for the first capture.")
        quiet, quiet_peak = capture_mic(mic, seconds)
        if not quiet:
            print("Mic returned no samples.")
            return "fail"
        print(f"Quiet peak: {quiet_peak}")
        if not auto_yes:
            input("Press Enter, then clap or speak near the mic...")
        print(f"Listening for {seconds:.1f} seconds. Make a sound now.")
        loud, loud_peak = capture_mic(mic, seconds)
        if not loud:
            print("Mic returned no samples on the second capture.")
            return "fail"
        print(f"Sound peak: {loud_peak}")
        sample_rate = int(getattr(mic, "sample_rate", sample_rate))
        channels = int(getattr(mic, "channels", channels))
        sample_width = int(getattr(mic, "sample_width", sample_width))
    finally:
        bag.close_all()

    write_wav(MIC_WAV, loud, sample_rate, channels, sample_width)
    print(f"Saved mic recording to {MIC_WAV}")
    print("Playing the recording back on the default output.")
    play_wav(MIC_WAV)
    return ask("Did you hear your recording played back?", auto_yes)


def check_servo(config: dict, mock: bool, auto_yes: bool, bag: DeviceBag) -> str:
    pins = servo_gpio_map(config)
    foods = list(config.get("foods") or pins.keys())
    print("\n=== servo ===")
    print("Four hopper-gate servos, one per food. PWM is signal only.")
    for food in foods:
        print(f"  {food}: GPIO {pins.get(food, '?')}")
    print("Keep button GPIO 17 and I2S 18/19/21 free.")
    print("Servo 5V must come from the separate 18W bank rail, not the Pi 5V pins.")
    print("18W at 5V is 3.6A. One LFD-01M stall is up to 1.1A, so move one servo at a time.")
    print("Grounds must be common. Keep hands clear of the horns and metering pockets.")
    print("Each cycle: pocket fills under the hopper, dumps to the open crow tray, then returns.")
    servo = bag.track(open_servo(config, mock))
    results: list[str] = []
    try:
        bank = ask("Exercise the whole servo bank, one food at a time?", auto_yes)
        if bank == "fail":
            return "fail"
        selected = foods if bank == "pass" else foods[:1]
        if bank == "skip":
            print("Bank prompt skipped; checking peanuts only.")
            selected = ["peanuts"]
        for food in selected:
            gpio = pins.get(food, "?")
            print(f"Moving the {food} servo on GPIO {gpio}: fill, dump, then return.")
            moved = servo.dispense(food)
            if not moved:
                print(f"servo.dispense({food!r}) returned false.")
                results.append("fail")
                continue
            results.append(
                ask(
                    f"Did the {food} hopper pocket fill, dump to the tray, and return?",
                    auto_yes,
                )
            )
        return combine(*results) if results else "fail"
    finally:
        bag.close_all()


def selected_parts(name: str | None) -> tuple[str, ...]:
    if not name:
        return PARTS
    return (PART_ALIASES.get(name, name),)


def print_summary(results: dict[str, str]) -> int:
    print("\n=== summary ===")
    failed = False
    for part in PARTS:
        if part not in results:
            continue
        status = results[part].upper()
        print(f"{part:8} {status}")
        if results[part] == "fail":
            failed = True
    if failed:
        print("FAIL")
        return 1
    print("PASS")
    return 0


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if not args.mock and not is_raspberry_pi():
        print("SKIP: not a Raspberry Pi")
        return 0

    config = load_config(args.db)
    hold_s = 0.05 if args.yes else 1.5
    mic_s = 0.4 if args.yes else 2.0
    bag = DeviceBag()
    results: dict[str, str] = {}

    print("CrowFeed Pi part checker")
    print("Stop the game first if it is running: sudo systemctl stop crowfeed.service")
    print("The display, camera, and GPIO cannot be shared with the slot app.")
    if args.mock:
        print("Mock devices are on. This dry-run does not talk to real hardware.")

    runners = {
        "display": lambda: check_display(config, args.mock, args.yes, bag, hold_s),
        "speaker": lambda: check_speaker(config, args.mock, args.yes, bag),
        "button": lambda: check_button(config, args.mock, args.yes, bag, args.timeout),
        "camera": lambda: check_camera(config, args.mock, args.yes, bag, hold_s),
        "mic": lambda: check_mic(config, args.mock, args.yes, bag, mic_s),
        "servo": lambda: check_servo(config, args.mock, args.yes, bag),
    }

    try:
        for part in selected_parts(args.part):
            try:
                results[part] = runners[part]()
            except Exception as exc:
                print(f"{part} failed: {exc}")
                results[part] = "fail"
            finally:
                bag.close_all()
            print(f"{part}: {results[part].upper()}")
    except KeyboardInterrupt:
        print("\nInterrupted. Closing the current device.")
        bag.close_all()
        return 1

    return print_summary(results)


if __name__ == "__main__":
    sys.exit(main())
