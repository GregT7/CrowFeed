"""Where the image and sound files are. Missing ones are generated on first use."""

from __future__ import annotations

from pathlib import Path

from config import REPO_ROOT
from slot_game.slot import FOODS, REEL_SYMBOLS

AUDIO_CUES = ("spin", "column_stop", "win", "lose", "drop", "busy", "out_of_food", "start", "count", "end")

ASSETS_DIR = REPO_ROOT / "assets"


def food_path(food: str) -> Path:
    if food not in REEL_SYMBOLS:
        raise ValueError(f"Unknown food symbol: {food!r}. Expected one of {REEL_SYMBOLS}.")
    return ASSETS_DIR / "foods" / f"{food}.png"


def small_food_path(food: str) -> Path:
    return food_path(food).parent / "small" / f"{food}.png"


def win_outline_path() -> Path:
    return ASSETS_DIR / "win_outline.png"


def lose_path() -> Path:
    return ASSETS_DIR / "lose.png"


def out_of_food_path() -> Path:
    return ASSETS_DIR / "out_of_food.png"


def cue_path(cue: str) -> Path:
    if cue not in AUDIO_CUES:
        raise ValueError(f"Unknown audio cue: {cue!r}. Expected one of {AUDIO_CUES}.")
    return ASSETS_DIR / "audio" / f"{cue}.wav"


def missing_asset_paths() -> list[Path]:
    paths = [food_path(food) for food in REEL_SYMBOLS]
    paths.extend(small_food_path(food) for food in REEL_SYMBOLS)
    paths.extend([win_outline_path(), lose_path(), out_of_food_path()])
    paths.extend(cue_path(cue) for cue in AUDIO_CUES)
    return [path for path in paths if not path.is_file()]


def ensure_assets() -> None:
    """Generate original PNG/WAV assets if any required file is missing."""
    if not missing_asset_paths():
        return
    from generate_assets import generate_all

    generate_all(force=False)
