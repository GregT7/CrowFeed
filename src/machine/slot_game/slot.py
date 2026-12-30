"""3x3 slot engine: row/column wins, optional diagonals, editable win_rate."""

from __future__ import annotations

import random
from collections import Counter
from typing import Iterable, Mapping, Optional, Sequence

FOODS = ("peanuts", "blueberries", "grapes", "mealworms")
BLANK = "blank"
REEL_SYMBOLS = FOODS + (BLANK,)

Grid = list[list[str]]


def reel_symbols(foods: Sequence[str]) -> tuple[str, ...]:
    """Foods on the reels. One food also puts blank on the reels so losses stay possible."""
    chosen = tuple(foods)
    if len(chosen) < 2:
        return chosen + (BLANK,)
    return chosen


def is_food(symbol: str) -> bool:
    return symbol in FOODS


def force_grid(grid: Sequence[Sequence[str]]) -> Grid:
    """Return a validated 3x3 copy of grid. Bench helper for known results."""
    if len(grid) != 3 or any(len(row) != 3 for row in grid):
        raise ValueError("grid must be 3x3")
    copied: Grid = []
    for row in grid:
        copied_row = []
        for symbol in row:
            if symbol not in REEL_SYMBOLS:
                raise ValueError(f"unknown symbol: {symbol!r}")
            copied_row.append(symbol)
        copied.append(copied_row)
    return copied


def detect_wins(
    grid: Sequence[Sequence[str]],
    vertical: bool = True,
    horizontal: bool = True,
    diagonal: bool = False,
) -> list[dict]:
    """Return winning lines. Diagonals win only when diagonal is on."""
    wins: list[dict] = []
    if horizontal:
        for row_index in range(3):
            food = grid[row_index][0]
            if is_food(food) and food == grid[row_index][1] == grid[row_index][2]:
                wins.append(
                    {
                        "kind": "row",
                        "index": row_index,
                        "food": food,
                        "cells": [[row_index, 0], [row_index, 1], [row_index, 2]],
                    }
                )
    if vertical:
        for col_index in range(3):
            food = grid[0][col_index]
            if is_food(food) and food == grid[1][col_index] == grid[2][col_index]:
                wins.append(
                    {
                        "kind": "col",
                        "index": col_index,
                        "food": food,
                        "cells": [[0, col_index], [1, col_index], [2, col_index]],
                    }
                )
    if diagonal:
        main = grid[0][0]
        if is_food(main) and main == grid[1][1] == grid[2][2]:
            wins.append(
                {
                    "kind": "diag",
                    "index": 0,
                    "food": main,
                    "cells": [[0, 0], [1, 1], [2, 2]],
                }
            )
        anti = grid[0][2]
        if is_food(anti) and anti == grid[1][1] == grid[2][0]:
            wins.append(
                {
                    "kind": "diag",
                    "index": 1,
                    "food": anti,
                    "cells": [[0, 2], [1, 1], [2, 0]],
                }
            )
    return wins


def is_payable(
    grid: Sequence[Sequence[str]],
    stock: Mapping[str, int],
    vertical: bool = True,
    horizontal: bool = True,
    diagonal: bool = False,
) -> bool:
    """True if every symbol is in stock and there are servings for every winning line."""
    if any(symbol != BLANK and stock.get(symbol, 0) <= 0 for row in grid for symbol in row):
        return False
    owed = Counter(
        win["food"]
        for win in detect_wins(grid, vertical=vertical, horizontal=horizontal, diagonal=diagonal)
    )
    return all(stock[food] >= lines for food, lines in owed.items())


def _random_symbol(rng: random.Random, foods: Sequence[str]) -> str:
    return rng.choice(list(foods))


def _fill_random(rng: random.Random, foods: Sequence[str]) -> Grid:
    return [[_random_symbol(rng, foods) for _ in range(3)] for _ in range(3)]


def _place_winning_line(
    grid: Grid,
    rng: random.Random,
    foods: Sequence[str],
    vertical: bool = True,
    horizontal: bool = True,
    diagonal: bool = False,
) -> None:
    kinds = []
    if horizontal:
        kinds.append("row")
    if vertical:
        kinds.append("col")
    if diagonal:
        kinds.extend(("diag", "anti"))
    if not kinds:
        kinds = ["row"]
    kind = rng.choice(kinds)
    food = _random_symbol(rng, foods)
    if kind == "row":
        index = rng.randrange(3)
        for col in range(3):
            grid[index][col] = food
    elif kind == "col":
        index = rng.randrange(3)
        for row in range(3):
            grid[row][index] = food
    elif kind == "diag":
        for i in range(3):
            grid[i][i] = food
    else:
        for i in range(3):
            grid[i][2 - i] = food


def _other_symbol(foods: Sequence[str], food: str) -> str:
    for symbol in reel_symbols(foods):
        if symbol != food:
            return symbol
    return BLANK


def _fallback_win(foods: Sequence[str], vertical: bool, horizontal: bool, diagonal: bool) -> Grid:
    food = foods[0]
    other = _other_symbol(foods, food)
    if horizontal:
        return [
            [food, food, food],
            [other, food, other],
            [other, other, food],
        ]
    if vertical:
        return [
            [food, other, other],
            [food, other, food],
            [food, food, other],
        ]
    return [
        [food, other, other],
        [other, food, other],
        [other, other, food],
    ]


def _fallback_lose(foods: Sequence[str]) -> Grid:
    a = foods[0]
    b = _other_symbol(foods, a)
    return [
        [a, a, b],
        [b, a, a],
        [a, b, b],
    ]


def generate_grid(
    win_rate: float,
    rng: Optional[random.Random] = None,
    foods: Iterable[str] = FOODS,
    stock: Optional[Mapping[str, int]] = None,
    vertical: bool = True,
    horizontal: bool = True,
    diagonal: bool = False,
) -> Grid:
    """Generate a 3x3 grid.

    win_rate is 0-100. 0 never produces a winning line. 100 always produces
    at least one winning line. Otherwise roughly win_rate percent of spins
    have at least one winning line.

    With stock (servings left per food), empty foods never appear and a win
    never owes more servings of a food than are left.

    One food in stock puts blank on the reels so win_rate can still produce a loss.
    """
    rng = rng if rng is not None else random.Random()
    if stock is not None:
        foods = [food for food in foods if stock.get(food, 0) > 0]
    food_list = tuple(foods)
    if len(food_list) < 1:
        raise ValueError("need at least 1 food in stock to fill a grid")
    symbols = reel_symbols(food_list)
    rate = max(0.0, min(100.0, float(win_rate)))
    should_win = rate >= 100.0 or (rate > 0.0 and rng.random() * 100.0 < rate)
    rules = {"vertical": vertical, "horizontal": horizontal, "diagonal": diagonal}

    if should_win:
        for _ in range(1000):
            grid = _fill_random(rng, symbols)
            _place_winning_line(grid, rng, food_list, **rules)
            if detect_wins(grid, **rules) and (stock is None or is_payable(grid, stock, **rules)):
                return grid
        return _fallback_win(food_list, vertical, horizontal, diagonal)

    for _ in range(10000):
        grid = _fill_random(rng, symbols)
        if not detect_wins(grid, **rules):
            return grid
    return _fallback_lose(food_list)
