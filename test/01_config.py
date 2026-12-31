"""TP-07/TP-14: settings live in SQLite and load_config reads them."""

from __future__ import annotations

import contextlib
import io
import json
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

import config  # noqa: E402
from config import DEFAULT_DB_PATH, load_config, save_config  # noqa: E402
from slot_game.slot import FOODS  # noqa: E402
from store.sqlite_store import Store  # noqa: E402

REQUIRED_KEYS = {
    "win_rate": 75,
    "total_reward_cutoff": 40,
    "roll_limit": 10,
    "starting_stock": 10,
    "foods": ["peanuts", "blueberries", "grapes", "mealworms"],
    "win_vertical": True,
    "win_horizontal": True,
    "win_diagonal": False,
    "button_gpio": 17,
    "servo_gpio": {
        "peanuts": 12,
        "blueberries": 13,
        "grapes": 16,
        "mealworms": 20,
    },
    "display_width": 1024,
    "display_height": 600,
    "flask_host": "0.0.0.0",
    "flask_port": 5000,
    "log_path": "logs/events.jsonl",
    "spin_ms": 7000,
    "column_stop_gap_ms": 2000,
    "result_pause_ms": 2000,
    "win_highlight_ms": 6000,
    "win_popup_ms": 10000,
    "mute": False,
    "debounce_ms": 50,
    "backend": "auto",
    "button_action": "slot",
    "pay_food": "peanuts",
    "play_start": True,
    "play_count": True,
    "play_end": True,
    "sound_start": True,
    "sound_count": True,
    "sound_spin": True,
    "sound_column_stop": True,
    "sound_win": True,
    "sound_lose": True,
    "sound_drop": True,
    "sound_busy": True,
    "sound_out_of_food": True,
    "sound_end": True,
}


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    check("default path", DEFAULT_DB_PATH == ROOT / "data" / "crowfeed.sqlite", str(DEFAULT_DB_PATH))
    with tempfile.TemporaryDirectory() as tmp:
        fresh = Path(tmp) / "fresh.sqlite"
        cfg = load_config(fresh)
        store = Store(fresh)
        stored = store.read_settings()
        store.close()
    check("load_config returns dict", isinstance(cfg, dict))
    check("defaults saved in the database", stored == cfg, str(stored))

    for key, expected in REQUIRED_KEYS.items():
        check(f"key {key}", key in cfg, "missing")
        if key in cfg:
            check(f"value {key}", cfg[key] == expected, f"got {cfg[key]!r}")

    check("FOODS match config", tuple(cfg.get("foods", [])) == FOODS)

    with tempfile.TemporaryDirectory() as tmp:
        edited = Path(tmp) / "crowfeed.sqlite"
        save_config({"win_rate": 0, "total_reward_cutoff": 2}, edited)
        loaded = load_config(edited)
        check("other settings kept", loaded["roll_limit"] == 10, str(loaded["roll_limit"]))
        check("edited win_rate", loaded["win_rate"] == 0, str(loaded["win_rate"]))
        check(
            "edited total_reward_cutoff",
            loaded["total_reward_cutoff"] == 2,
            str(loaded["total_reward_cutoff"]),
        )

        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            code = config.main(
                ["--db", str(edited), "audio_device=plughw:2,0", "mute=true", "servo_gpio.peanuts=5"]
            )
            bad = config.main(["--db", str(edited), "win_rate=500"])
        loaded = load_config(edited)
        check("command line edit", code == 0 and loaded.get("audio_device") == "plughw:2,0", str(loaded))
        check("command line flag", loaded["mute"] is True)
        check(
            "command line pin",
            loaded["servo_gpio"] == {**cfg["servo_gpio"], "peanuts": 5},
            str(loaded["servo_gpio"]),
        )
        check("bad edit rejected", bad == 1 and loaded["win_rate"] == 0)

        legacy = Path(tmp) / "config.json"
        legacy.write_text(json.dumps({"win_rate": 30, "db_path": "x.sqlite"}), encoding="utf-8")
        config.DEFAULT_DB_PATH = Path(tmp) / "migrated.sqlite"
        config.LEGACY_CONFIG_PATH = legacy
        migrated = load_config()
        check("old config.json imported", migrated["win_rate"] == 30 and "db_path" not in migrated, str(migrated))
        save_config({"win_rate": 40})
        check("old config.json imported once", load_config()["win_rate"] == 40)

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
