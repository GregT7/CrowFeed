"""Run CrowFeed tests 00-10 and 13 in order and stop at the first failure."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEST_DIR = Path(__file__).resolve().parent

TESTS = [
    "00_structure.py",
    "01_config.py",
    "02_slot_engine.py",
    "03_stock.py",
    "04_round.py",
    "05_event_log.py",
    "06_display.py",
    "07_audio.py",
    "08_button_servo.py",
    "09_flask.py",
    "10_full_mock_session.py",
    "13_recordings.py",
    "13_sqlite_logs.py",
    "13_health.py",
    "13_settings.py",
    "13_wifi_ssh.py",
    "14_live_logs.py",
    "14_health_logs.py",
    "15_desktop.py",
    "16_combine.py",
    "17_restart.py",
    "18_play_settings.py",
    "19_settings_log.py",
    "20_feed_now.py",
    "21_presets.py",
    "22_icon.py",
    "23_realtime_video.py",
    "24_training_screens.py",
    "25_feed_lock.py",
    "26_live_session.py",
    "27_delete_recording.py",
    "28_cabinet.py",
    "29_release_fixes.py",
]


def main() -> int:
    env = os.environ.copy()
    env.setdefault("SDL_VIDEODRIVER", "dummy")
    env.setdefault("SDL_AUDIODRIVER", "dummy")
    env.setdefault("CROWFEED_HEADLESS", "1")
    env.setdefault("PYTHONUNBUFFERED", "1")

    for name in TESTS:
        path = TEST_DIR / name
        print(f"=== {name} ===", flush=True)
        if not path.is_file():
            print(f"FAIL: missing {path}")
            return 1
        completed = subprocess.run(
            [sys.executable, str(path)],
            cwd=str(ROOT),
            env=env,
        )
        if completed.returncode != 0:
            print(f"STOP: {name} failed with exit {completed.returncode}")
            return completed.returncode or 1
    print("ALL PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
