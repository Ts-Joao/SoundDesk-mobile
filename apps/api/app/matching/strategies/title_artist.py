import re
import unicodedata
from difflib import SequenceMatcher
from typing import Any, Dict

from app.core.media_utils import to_int_duration
from app.matching.strategies.base import MatchStrategy

_NOISE_PATTERNS = (
    r"\((?:official\s+)?(?:music\s+)?(?:video|audio|lyric(?:s)?|visualizer|hd|4k|hq|explicit|clean)\)",
    r"\[(?:official\s+)?(?:music\s+)?(?:video|audio|lyric(?:s)?|visualizer|hd|4k|hq|explicit|clean)\]",
    r"\b(?:feat\.?|ft\.?)\s+[^-\(\)\[\]]+",
    r"\bofficial\s+(?:music\s+)?(?:video|audio|lyric\s+video|visualizer)\b",
)

_PENALTY_KEYWORDS = (
    "live",
    "ao vivo",
    "cover",
    "karaoke",
    "instrumental",
    "remix",
    "sped up",
    "slowed",
    "reverb",
    "8d",
    "nightcore",
    "reaction",
    "tutorial",
    "parody",
    "teaser",
    "trailer",
    "1 hour",
)


def normalize_text(text: str) -> str:
    """Normalize text by stripping diacritics, noise tags, and punctuation."""
    if not text:
        return ""
    decomposed = unicodedata.normalize("NFKD", text)
    no_accents = "".join(
        ch for ch in decomposed if unicodedata.category(ch) != "Mn"
    )
    cleaned = no_accents.lower()
    for pattern in _NOISE_PATTERNS:
        cleaned = re.sub(pattern, " ", cleaned, flags=re.IGNORECASE)
    cleaned = re.sub(r"[^\w\s]", " ", cleaned)
    return re.sub(r"\s+", " ", cleaned).strip()


class TitleArtistDurationStrategy(MatchStrategy):
    """Scores candidates by title similarity, artist, duration, and variant."""

    def score(
        self,
        target_title: str,
        target_artist: str | None,
        target_duration: int | None,
        candidate: Dict[str, Any],
    ) -> float:
        cand_title_raw = candidate.get("title") or ""
        cand_channel_raw = (
            candidate.get("channel") or candidate.get("uploader") or ""
        )

        norm_target_title = normalize_text(target_title)
        norm_target_artist = normalize_text(target_artist or "")
        norm_cand_title = normalize_text(cand_title_raw)
        norm_cand_channel = normalize_text(cand_channel_raw)

        cand_title_stripped = norm_cand_title
        if " - " in cand_title_raw:
            _, after_dash = cand_title_raw.split(" - ", 1)
            cand_title_stripped = normalize_text(after_dash)

        seq_full = SequenceMatcher(
            None, norm_target_title, norm_cand_title
        ).ratio()
        seq_stripped = SequenceMatcher(
            None, norm_target_title, cand_title_stripped
        ).ratio()
        title_seq = max(seq_full, seq_stripped)

        target_tokens = set(norm_target_title.split())
        cand_tokens = set(norm_cand_title.split())
        token_overlap = (
            len(target_tokens & cand_tokens) / len(target_tokens)
            if target_tokens
            else 0.0
        )
        score = (0.35 * title_seq) + (0.25 * token_overlap)

        artist_matched = False
        if norm_target_artist:
            primary_artist = normalize_text(
                (target_artist or "").split(",")[0]
            )
            artist_tokens = set(primary_artist.split())
            combined_cand = f"{norm_cand_title} {norm_cand_channel}"
            if primary_artist and primary_artist in combined_cand:
                score += 0.25
                artist_matched = True
            elif artist_tokens and artist_tokens.issubset(
                set(combined_cand.split())
            ):
                score += 0.20
                artist_matched = True

        channel_lower = cand_channel_raw.lower()
        if "- topic" in channel_lower or "vevo" in channel_lower:
            score += 0.10 if artist_matched or not norm_target_artist else 0.04
        elif "official" in cand_title_raw.lower() and artist_matched:
            score += 0.05

        cand_duration = to_int_duration(candidate.get("duration"))
        if target_duration is not None and cand_duration is not None:
            diff = abs(target_duration - cand_duration)
            if diff <= 3:
                score += 0.15
            elif diff <= 10:
                score += 0.10
            elif diff <= 25:
                score += 0.04
            elif diff > 180:
                score -= 0.45
            elif diff > 60:
                score -= 0.25

        target_raw_lower = f"{target_title} {target_artist or ''}".lower()
        cand_raw_lower = cand_title_raw.lower()
        for keyword in _PENALTY_KEYWORDS:
            if keyword in cand_raw_lower and keyword not in target_raw_lower:
                score -= 0.30
                break

        return round(max(0.0, min(1.0, score)), 3)
