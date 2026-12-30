"""TP-05/06/07/08: row/column wins, diagonals lose, win_rate, multi-line."""

from __future__ import annotations

import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "src" / "machine"))

from slot_game.slot import BLANK, FOODS, detect_wins, force_grid, generate_grid, is_payable  # noqa: E402


def _grid(rows):
    return force_grid(rows)


def main() -> int:
    failures: list[str] = []

    def check(name: str, cond: bool, detail: str = "") -> None:
        if not cond:
            failures.append(f"{name}: {detail}" if detail else name)

    check("FOODS tuple", FOODS == ("peanuts", "blueberries", "grapes", "mealworms"))

    foods = list(FOODS)
    filler = [
        [foods[0], foods[1], foods[2]],
        [foods[1], foods[2], foods[3]],
        [foods[2], foods[3], foods[0]],
    ]

    for row in range(3):
        grid = [list(r) for r in filler]
        grid[row] = [foods[0], foods[0], foods[0]]
        # Keep other rows from accidentally matching if filler was overwritten.
        if row != 0:
            grid[0] = [foods[1], foods[2], foods[3]]
        if row != 1:
            grid[1] = [foods[2], foods[3], foods[1]]
        if row != 2:
            grid[2] = [foods[3], foods[1], foods[2]]
        grid[row] = [foods[0], foods[0], foods[0]]
        wins = detect_wins(grid)
        row_wins = [w for w in wins if w["kind"] == "row" and w["index"] == row]
        check(f"row {row} win", len(row_wins) == 1, str(wins))
        if row_wins:
            check(f"row {row} food", row_wins[0]["food"] == foods[0])
            check(
                f"row {row} cells",
                row_wins[0]["cells"] == [[row, 0], [row, 1], [row, 2]],
            )

    for col in range(3):
        grid = [
            [foods[1], foods[2], foods[3]],
            [foods[2], foods[3], foods[1]],
            [foods[3], foods[1], foods[2]],
        ]
        for row in range(3):
            grid[row][col] = foods[3]
        wins = detect_wins(grid)
        col_wins = [w for w in wins if w["kind"] == "col" and w["index"] == col]
        check(f"col {col} win", len(col_wins) == 1, str(wins))
        if col_wins:
            check(f"col {col} food", col_wins[0]["food"] == foods[3])
            check(
                f"col {col} cells",
                col_wins[0]["cells"] == [[0, col], [1, col], [2, col]],
            )

    diag = _grid(
        [
            [foods[0], foods[1], foods[2]],
            [foods[1], foods[0], foods[3]],
            [foods[2], foods[3], foods[0]],
        ]
    )
    check("main diagonal is not a win", detect_wins(diag) == [], str(detect_wins(diag)))

    anti = _grid(
        [
            [foods[1], foods[2], foods[0]],
            [foods[3], foods[0], foods[1]],
            [foods[0], foods[2], foods[3]],
        ]
    )
    check("anti diagonal is not a win", detect_wins(anti) == [], str(detect_wins(anti)))

    diag_on = detect_wins(diag, diagonal=True)
    check("main diagonal wins when enabled", any(w["kind"] == "diag" and w["index"] == 0 for w in diag_on), str(diag_on))
    anti_on = detect_wins(anti, diagonal=True)
    check("anti diagonal wins when enabled", any(w["kind"] == "diag" and w["index"] == 1 for w in anti_on), str(anti_on))

    # A row and a column of different foods cannot both win: they share a cell.
    # Two rows of different foods is a valid multi-line, multi-food grid.
    multi = _grid(
        [
            ["peanuts", "peanuts", "peanuts"],
            ["grapes", "grapes", "grapes"],
            ["blueberries", "mealworms", "blueberries"],
        ]
    )
    wins = detect_wins(multi)
    kinds = {(w["kind"], w["index"], w["food"]) for w in wins}
    check("multi row peanuts", ("row", 0, "peanuts") in kinds, str(wins))
    check("multi row grapes", ("row", 1, "grapes") in kinds, str(wins))
    check("multi two foods", {w["food"] for w in wins} == {"peanuts", "grapes"}, str(wins))
    check("row ignored when horizontal off", detect_wins(multi, horizontal=False, vertical=False) == [])

    rng = random.Random(5)
    diag_misses = 0
    for _ in range(20):
        grid = generate_grid(100, rng=rng, vertical=False, horizontal=False, diagonal=True)
        if not detect_wins(grid, vertical=False, horizontal=False, diagonal=True):
            diag_misses += 1
    check("diagonal-only win_rate 100 always wins", diag_misses == 0, f"misses={diag_misses}")

    rng = random.Random(1)
    zero_wins = 0
    for _ in range(40):
        if detect_wins(generate_grid(0, rng=rng)):
            zero_wins += 1
    check("win_rate 0 never wins", zero_wins == 0, f"wins={zero_wins}")

    rng = random.Random(2)
    hundred_misses = 0
    for _ in range(40):
        if not detect_wins(generate_grid(100, rng=rng)):
            hundred_misses += 1
    check("win_rate 100 always wins", hundred_misses == 0, f"misses={hundred_misses}")

    rng = random.Random(3)
    sample = 400
    hits = sum(1 for _ in range(sample) if detect_wins(generate_grid(25, rng=rng)))
    ratio = hits / sample
    check("win_rate 25 roughly 25%", 0.15 <= ratio <= 0.35, f"ratio={ratio:.3f}")

    # Empty foods stay off the reels, and a win never owes more than is left.
    rng = random.Random(4)
    for stock in (
        {"peanuts": 0, "blueberries": 5, "grapes": 1, "mealworms": 2},
        {"peanuts": 1, "blueberries": 0, "grapes": 0, "mealworms": 1},
    ):
        for rate in (0, 25, 100):
            grids = [generate_grid(rate, rng=rng, stock=stock) for _ in range(300)]
            check(f"rate {rate} stays in stock", all(is_payable(g, stock) for g in grids), str(stock))
            wins = sum(1 for g in grids if detect_wins(g))
            low, high = {0: (0, 0), 25: (45, 105), 100: (300, 300)}[rate]
            check(f"rate {rate} holds with foods missing", low <= wins <= high, f"{wins}/300 {stock}")

    forced = force_grid(
        [
            ["grapes", "grapes", "grapes"],
            ["peanuts", "blueberries", "mealworms"],
            ["mealworms", "peanuts", "blueberries"],
        ]
    )
    check("force_grid copy", forced[0] == ["grapes", "grapes", "grapes"])

    blanks = _grid(
        [
            [BLANK, BLANK, BLANK],
            ["peanuts", BLANK, "peanuts"],
            [BLANK, "peanuts", BLANK],
        ]
    )
    check("three blanks never win", detect_wins(blanks) == [], str(detect_wins(blanks)))
    mixed = _grid(
        [
            ["peanuts", "peanuts", BLANK],
            [BLANK, "peanuts", "peanuts"],
            ["peanuts", BLANK, "peanuts"],
        ]
    )
    check("a line with a blank never wins", detect_wins(mixed) == [], str(detect_wins(mixed)))

    rng = random.Random(46)
    peanuts = ("peanuts",)
    stock = {"peanuts": 4}
    wins = losses = 0
    blank_seen = False
    for rate, expect_win in ((100, True), (0, False)):
        for _ in range(40):
            grid = generate_grid(rate, rng=rng, foods=peanuts, stock=stock)
            check("peanuts-only stays payable", is_payable(grid, stock), str(grid))
            symbols = {symbol for row in grid for symbol in row}
            check("peanuts-only uses peanuts or blank", symbols <= {"peanuts", BLANK}, str(grid))
            blank_seen = blank_seen or BLANK in symbols
            won = bool(detect_wins(grid))
            if expect_win:
                wins += int(won)
            else:
                losses += int(not won)
    check("peanuts-only win_rate 100 always wins", wins == 40, f"wins={wins}")
    check("peanuts-only win_rate 0 never wins", losses == 40, f"losses={losses}")
    check("peanuts-only grids include blank", blank_seen)

    rng = random.Random(47)
    sample = 200
    hits = sum(1 for _ in range(sample) if detect_wins(generate_grid(25, rng=rng, foods=peanuts)))
    ratio = hits / sample
    check("peanuts-only win_rate 25 roughly 25%", 0.12 <= ratio <= 0.40, f"ratio={ratio:.3f}")

    if failures:
        print("FAIL")
        for item in failures:
            print(item)
        return 1
    print("PASS")
    return 0


if __name__ == "__main__":
    sys.exit(main())
