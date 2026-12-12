from abc import ABC, abstractmethod
from typing import Any, Dict


class MatchStrategy(ABC):
    """Base strategy for scoring YouTube search candidates."""

    @abstractmethod
    def score(
        self,
        target_title: str,
        target_artist: str | None,
        target_duration: int | None,
        candidate: Dict[str, Any],
    ) -> float:
        pass
