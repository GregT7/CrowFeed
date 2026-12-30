"""Load and save editable CrowFeed configuration."""

from __future__ import annotations

import json
import math
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CONFIG_PATH = REPO_ROOT / "config.json"

KNOWN_FOODS = ("peanuts", "blueberries", "grapes", "mealworms")
BUTTON_ACTIONS = ("none", "pay", "slot")
PLAY_FLAGS = ("play_start", "play_count", "play_end")
SOUND_FLAGS = (
    "sound_start",
    "sound_count",
    "sound_spin",
    "sound_column_stop",
    "sound_win",
    "sound_lose",
    "sound_drop",
    "sound_busy",
    "sound_out_of_food",
    "sound_end",
)
SETTINGS_KEYS = (
    "win_rate",
    "foods",
    "win_vertical",
    "win_horizontal",
    "win_diagonal",
    "total_reward_cutoff",
    "roll_limit",
    "button_action",
    "pay_food",
    *PLAY_FLAGS,
    *SOUND_FLAGS,
)

# Machine settings the app can also change: key -> (default, lowest, highest).
MACHINE_SETTINGS = {
    "starting_stock": (10, 1, 1000),
    "display_width": (1024, 640, 3840),
    "display_height": (600, 400, 2160),
    "spin_ms": (7000, 0, 30000),
    "column_stop_gap_ms": (2000, 0, 10000),
    "result_pause_ms": (2000, 0, 30000),
    "win_highlight_ms": (6000, 0, 60000),
    "win_popup_ms": (10000, 0, 60000),
    "debounce_ms": (50, 0, 1000),
}


def load_config(path=None) -> dict:
    """Load config.json from the repo root, or from an explicit path.

    CLI and environment overrides can be layered on later. This loader stays
    a simple JSON read so operators can edit win_rate and total_reward_cutoff
    without rewriting the slot app.
    """
    config_path = Path(path) if path is not None else DEFAULT_CONFIG_PATH
    with config_path.open(encoding="utf-8") as handle:
        data = json.load(handle)
    if not isinstance(data, dict):
        raise ValueError(f"Config at {config_path} must be a JSON object")
    return data


def save_config(data: dict, path=None) -> None:
    """Write config.json so the next boot uses the same operator settings."""
    config_path = Path(path) if path is not None else DEFAULT_CONFIG_PATH
    tmp_path = config_path.with_suffix(config_path.suffix + ".tmp")
    text = json.dumps(data, indent=2) + "\n"
    tmp_path.write_text(text, encoding="utf-8")
    tmp_path.replace(config_path)


def operator_settings(config: dict) -> dict:
    """The settings the phone app reads and writes."""
    foods = config.get("foods") or list(KNOWN_FOODS)
    return {
        "win_rate": _as_number(config.get("win_rate", 75)),
        "foods": [food for food in KNOWN_FOODS if food in foods],
        "win_vertical": bool(config.get("win_vertical", True)),
        "win_horizontal": bool(config.get("win_horizontal", True)),
        "win_diagonal": bool(config.get("win_diagonal", False)),
        "total_reward_cutoff": int(config.get("total_reward_cutoff", 40)),
        "roll_limit": int(config.get("roll_limit", 10)),
        "button_action": str(config.get("button_action", "slot")),
        "pay_food": str(config.get("pay_food", "peanuts")),
        **{key: bool(config.get(key, True)) for key in PLAY_FLAGS},
        **{key: bool(config.get(key, True)) for key in SOUND_FLAGS},
        **{key: int(config.get(key, default)) for key, (default, _, _) in MACHINE_SETTINGS.items()},
        "mute": bool(config.get("mute", False)),
    }


def normalize_settings(payload, current: dict | None = None) -> dict:
    """Validate a settings object from the app. Missing keys keep current values."""
    if not isinstance(payload, dict):
        raise ValueError("settings must be a JSON object")
    base = operator_settings(current or {})
    merged = dict(base)
    for key in SETTINGS_KEYS:
        if key in payload:
            merged[key] = payload[key]

    try:
        win_rate = float(merged["win_rate"])
    except (TypeError, ValueError) as exc:
        raise ValueError("win_rate must be a number from 0 to 100") from exc
    if win_rate < 0 or win_rate > 100:
        raise ValueError("win_rate must be a number from 0 to 100")

    foods = merged["foods"]
    if not isinstance(foods, (list, tuple)):
        raise ValueError("foods must be a list")
    chosen = []
    for food in foods:
        name = str(food)
        if name not in KNOWN_FOODS:
            raise ValueError(f"unknown food: {name}")
        if name not in chosen:
            chosen.append(name)
    chosen = [food for food in KNOWN_FOODS if food in chosen]
    if len(chosen) < 1:
        raise ValueError("pick at least one food")

    vertical = _as_bool(merged["win_vertical"], "win_vertical")
    horizontal = _as_bool(merged["win_horizontal"], "win_horizontal")
    diagonal = _as_bool(merged["win_diagonal"], "win_diagonal")
    if not (vertical or horizontal or diagonal):
        raise ValueError("pick at least one winning rule")

    try:
        cutoff = int(merged["total_reward_cutoff"])
        roll_limit = int(merged["roll_limit"])
    except (TypeError, ValueError) as exc:
        raise ValueError("total_reward_cutoff and roll_limit must be whole numbers") from exc
    if cutoff < 1:
        raise ValueError("total_reward_cutoff must be at least 1")
    if roll_limit < 1:
        raise ValueError("roll_limit must be at least 1")

    button_action = str(merged.get("button_action", "slot"))
    if button_action not in BUTTON_ACTIONS:
        raise ValueError("button_action must be none, pay, or slot")
    pay_food = str(merged.get("pay_food", "peanuts"))
    if pay_food not in KNOWN_FOODS:
        raise ValueError(f"unknown food: {pay_food}")

    flags = {}
    for key in (*PLAY_FLAGS, *SOUND_FLAGS):
        flags[key] = _as_bool(merged.get(key, True), key)

    return {
        "win_rate": _as_number(win_rate),
        "foods": chosen,
        "win_vertical": vertical,
        "win_horizontal": horizontal,
        "win_diagonal": diagonal,
        "total_reward_cutoff": cutoff,
        "roll_limit": roll_limit,
        "button_action": button_action,
        "pay_food": pay_food,
        **flags,
        **{key: _machine_setting(key, payload, base) for key in MACHINE_SETTINGS},
        "mute": _as_bool(payload.get("mute", base["mute"]), "mute"),
    }


def _machine_setting(key: str, payload: dict, base: dict) -> int:
    if key not in payload:
        return base[key]
    _, low, high = MACHINE_SETTINGS[key]
    value = payload[key]
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
        raise ValueError(f"{key} must be a number")
    value = int(round(value))
    # A value already in use stays valid even when it sits outside the range.
    if value != base[key] and not low <= value <= high:
        raise ValueError(f"{key} must be from {low} to {high}")
    return value


def _as_number(value):
    number = float(value)
    if number == int(number):
        return int(number)
    return number


def _as_bool(value, name: str) -> bool:
    if isinstance(value, bool):
        return value
    raise ValueError(f"{name} must be true or false")
