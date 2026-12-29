"""3x3 slot engine: row/column wins only, editable win_rate."""

from __future__ import annotations

import random
from collections import Counter
from typing import Iterable, Mapping, Optional, Sequence

FOODS = ("peanuts", "blueberries", "grapes", "mealworms")

Grid = list[list[str]]


def force_grid(grid: Sequence[Sequence[str]]) -> Grid:
    """Return a validated 3x3 copy of grid. Bench helper for known results."""
    if len(grid) != 3 or any(len(row) != 3 for row in grid):
        raise ValueError("grid must be 3x3")
    copied: Grid = []
    for row in grid:
        copied_row = []
        for symbol in row:
            if symbol not in FOODS:
                raise ValueError(f"unknown symbol: {symbol!r}")
            copied_row.append(symbol)
        copied.append(copied_row)
    return copied


def detect_wins(grid: Sequence[Sequence[str]]) -> list[dict]:
    """Return row and column wins. Diagonals never win."""
    wins: list[dict] = []
    for row_index in range(3):
        food = grid[row_index][0]
        if food == grid[row_index][1] == grid[row_index][2]:
            wins.append(
                {
                    "kind": "row",
                    "index": row_index,
                    "food": food,
                    "cells": [[row_index, 0], [row_index, 1], [row_index, 2]],
                }
            )
    for col_index in range(3):
        food = grid[0][col_index]
        if food == grid[1][col_index] == grid[2][col_index]:
            wins.append(
                {
                    "kind": "col",
                    "index": col_index,
                    "food": food,
                    "cells": [[0, col_index], [1, col_index], [2, col_index]],
                }
            )
    return wins


def is_payable(grid: Sequence[Sequence[str]], stock: Mapping[str, int]) -> bool:
    """True if every symbol is in stock and there are servings for every winning line."""
    if any(stock.get(symbol, 0) <= 0 for row in grid for symbol in row):
        return False
    owed = Counter(win["food"] for win in detect_wins(grid))
    return all(stock[food] >= lines for food, lines in owed.items())


def _random_symbol(rng: random.Random, foods: Sequence[str]) -> str:
    return rng.choice(list(foods))


def _fill_random(rng: random.Random, foods: Sequence[str]) -> Grid:
    return [[_random_symbol(rng, foods) for _ in range(3)] for _ in range(3)]


def _place_winning_line(grid: Grid, rng: random.Random, foods: Sequence[str]) -> None:
    kind = rng.choice(("row", "col"))
    index = rng.randrange(3)
    food = _random_symbol(rng, foods)
    if kind == "row":
        for col in range(3):
            grid[index][col] = food
    else:
        for row in range(3):
            grid[row][index] = food


def generate_grid(
    win_rate: float,
    rng: Optional[random.Random] = None,
    foods: Iterable[str] = FOODS,
    stock: Optional[Mapping[str, int]] = None,
) -> Grid:
    """Generate a 3x3 grid.

    win_rate is 0-100. 0 never produces a winning line. 100 always produces
    at least one winning line. Otherwise roughly win_rate percent of spins
    have at least one winning line.

    With stock (servings left per food), empty foods never appear and a win
    never owes more servings of a food than are left.
    """
    rng = rng if rng is not None else random.Random()
    if stock is not None:
        foods = [food for food in foods if stock.get(food, 0) > 0]
    food_list = tuple(foods)
    if len(food_list) < 2:
        raise ValueError("need at least 2 foods in stock to fill a grid")
    rate = max(0.0, min(100.0, float(win_rate)))
    should_win = rate >= 100.0 or (rate > 0.0 and rng.random() * 100.0 < rate)

    if should_win:
        for _ in range(1000):
            grid = _fill_random(rng, food_list)
            _place_winning_line(grid, rng, food_list)
            if stock is None or is_payable(grid, stock):
                return grid
        # Fallback: a guaranteed single-row win.
        food, other = food_list[:2]
        return [
            [food, food, food],
            [other, food_list[0], other],
            [other, other, food_list[0]],
        ]

    for _ in range(10000):
        grid = _fill_random(rng, food_list)
        if not detect_wins(grid):
            return grid
    # Extremely unlikely fallback: a checker-like non-winning layout.
    a, b, c, d = (food_list + food_list)[:4]
    return [
        [a, b, c],
        [b, c, a],
        [c, a, d],
    ]
