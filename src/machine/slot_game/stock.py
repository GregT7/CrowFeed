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
        # Hoppers keep a count even when a food is off the reels, so Feed Now can still drop it.
        self._remaining = {food: self.starting_stock for food in FOODS}
        # What each hopper held when it was last filled.
        self._loaded = dict(self._remaining)
        self.total_rewards = 0

    def available(self) -> tuple[str, ...]:
        """Foods with at least one serving left. Only these go on the reels."""
        return tuple(food for food in self.foods if self._remaining.get(food, 0) > 0)

    def can_start_round(self) -> bool:
        if self.total_rewards >= self.cutoff:
            return False
        # One remaining food can still play; blanks keep a loss possible.
        return len(self.available()) >= 1

    def apply_dispense(self, food: str) -> None:
        """Decrement one serving after a successful dispense."""
        if food not in self._remaining:
            raise KeyError(f"unknown food: {food!r}")
        if self._remaining[food] > 0:
            self._remaining[food] -= 1
        self.total_rewards += 1

    def remaining(self) -> dict:
        return dict(self._remaining)

    def loaded(self) -> dict:
        """Servings of each food when its hopper was last filled."""
        return dict(self._loaded)

    def set_remaining(self, food: str, count: int) -> None:
        """Set how many servings of [food] are left. A new count is a refill."""
        if food not in self._remaining:
            raise KeyError(f"unknown food: {food!r}")
        count = max(0, int(count))
        if count != self._remaining[food]:
            self._loaded[food] = count
        self._remaining[food] = count

    def is_stopped(self) -> bool:
        return not self.can_start_round()

    def restore(
        self,
        remaining: dict,
        total_rewards: int,
        starting_stock: Optional[int] = None,
        loaded: Optional[dict] = None,
    ) -> None:
        """Put back servings saved before a restart.

        A changed starting_stock shifts each saved count by the same amount.
        """
        shift = 0 if starting_stock is None else self.starting_stock - int(starting_stock)
        for food in FOODS:
            if food in remaining:
                self._remaining[food] = max(0, int(remaining[food]) + shift)
                filled = self._loaded[food]
                if loaded and food in loaded:
                    filled = int(loaded[food]) + shift
                self._loaded[food] = max(filled, self._remaining[food])
        self.total_rewards = max(0, int(total_rewards))

    def set_cutoff(self, cutoff: int) -> None:
        self.cutoff = int(cutoff)

    def set_foods(self, foods: Iterable[str]) -> None:
        """Change which foods appear on the reels. Hopper counts stay put."""
        self.foods = tuple(foods)
        for food in FOODS:
            self._remaining.setdefault(food, self.starting_stock)
            self._loaded.setdefault(food, self.starting_stock)
