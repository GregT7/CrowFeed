"""Per-food stock and session total-reward cutoff."""

from __future__ import annotations

from typing import Iterable, Optional

from slot_game.slot import FOODS


class Stock:
    def __init__(
        self,
        starting_stock: int = 10,
        cutoff: int = 40,
        foods: Optional[Iterable[str]] = None,
    ):
        self.foods = tuple(foods) if foods is not None else FOODS
        self.starting_stock = int(starting_stock)
        self.cutoff = int(cutoff)
        self._remaining = {food: self.starting_stock for food in self.foods}
        self.total_rewards = 0

    def available(self) -> tuple[str, ...]:
        """Foods with at least one serving left. Only these go on the reels."""
        return tuple(food for food, count in self._remaining.items() if count > 0)

    def can_start_round(self) -> bool:
        if self.total_rewards >= self.cutoff:
            return False
        # With a single food every line would match, so no spin could ever lose.
        return len(self.available()) >= 2

    def apply_dispense(self, food: str) -> None:
        """Decrement one serving after a successful dispense."""
        if food not in self._remaining:
            raise KeyError(f"unknown food: {food!r}")
        if self._remaining[food] > 0:
            self._remaining[food] -= 1
        self.total_rewards += 1

    def remaining(self) -> dict:
        return dict(self._remaining)

    def set_remaining(self, food: str, count: int) -> None:
        """Set how many servings of [food] are left."""
        if food not in self._remaining:
            raise KeyError(f"unknown food: {food!r}")
        self._remaining[food] = max(0, int(count))

    def is_stopped(self) -> bool:
        return not self.can_start_round()

    def restore(self, remaining: dict, total_rewards: int, starting_stock: Optional[int] = None) -> None:
        """Put back servings saved before a restart.

        A changed starting_stock shifts each saved count by the same amount.
        """
        shift = 0 if starting_stock is None else self.starting_stock - int(starting_stock)
        for food in self.foods:
            if food in remaining:
                self._remaining[food] = max(0, int(remaining[food]) + shift)
        self.total_rewards = max(0, int(total_rewards))

    def set_cutoff(self, cutoff: int) -> None:
        self.cutoff = int(cutoff)

    def set_foods(self, foods: Iterable[str]) -> None:
        """Keep remaining servings for foods that stay selected."""
        new_foods = tuple(foods)
        remaining = {}
        for food in new_foods:
            remaining[food] = self._remaining.get(food, self.starting_stock)
        self.foods = new_foods
        self._remaining = remaining
