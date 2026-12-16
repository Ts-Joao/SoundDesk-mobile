import re
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from difflib import SequenceMatcher
from typing import Any, Dict, List, Sequence

import yt_dlp

from app.core.config import settings
from app.core.media_utils import extract_thumbnail, to_int_duration
from app.matching.schemas import MatchCandidate, MatchResult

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


class YoutubeMatchingService:
    """Searches YouTube via yt-dlp and ranks candidates for a track."""

    def __init__(
        self,
        max_results: int | None = None,
        max_workers: int | None = None,
        min_score: float | None = None,
    ):
        raw_results = max_results or settings.MATCH_SEARCH_RESULTS
        self.max_results = max(1, min(raw_results, 10))
        self.max_workers = max(1, min(max_workers or settings.MATCH_MAX_WORKERS, 10))
        self.min_score = (
            settings.MATCH_MIN_SCORE if min_score is None else min_score
        )

    @staticmethod
    def build_search_query(title: str, artist: str | None = None) -> str:
        clean_title = (title or "").strip()
        clean_artist = (artist or "").strip()
        if clean_artist:
            primary_artist = clean_artist.split(",")[0].strip()
            return f"{primary_artist} - {clean_title}".strip(" -")
        return clean_title

    def _search_ytdlp(self, query: str) -> List[Dict[str, Any]]:
        ydl_opts = {
            "quiet": True,
            "no_warnings": True,
            "extract_flat": True,
            "skip_download": True,
            "ignoreerrors": True,
            "socket_timeout": settings.YTDLP_TIMEOUT_SECONDS,
        }
        with yt_dlp.YoutubeDL(ydl_opts) as ydl:
            result = ydl.extract_info(
                f"ytsearch{self.max_results}:{query}",
                download=False,
            )
        if not result or not isinstance(result, dict):
            return []
        entries = result.get("entries") or []
        return [
            entry
            for entry in entries
            if isinstance(entry, dict) and entry.get("id") and entry.get("title")
        ]

    @staticmethod
    def score_candidate(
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

    def match_track(
        self,
        title: str,
        artist: str | None = None,
        duration: int | None = None,
    ) -> MatchResult:
        query = self.build_search_query(title=title, artist=artist)
        if not query:
            return MatchResult(
                matched=False,
                query="",
                error="Empty search query",
            )

        try:
            entries = self._search_ytdlp(query)
        except Exception as exc:
            return MatchResult(
                matched=False,
                query=query,
                error=str(exc),
            )

        if not entries:
            return MatchResult(matched=False, query=query)

        scored_candidates: List[MatchCandidate] = []
        for entry in entries:
            video_id = str(entry["id"])
            cand_score = self.score_candidate(
                target_title=title,
                target_artist=artist,
                target_duration=duration,
                candidate=entry,
            )
            scored_candidates.append(
                MatchCandidate(
                    video_id=video_id,
                    title=entry.get("title") or "",
                    channel=entry.get("channel") or entry.get("uploader"),
                    duration=to_int_duration(entry.get("duration")),
                    thumbnail_url=extract_thumbnail(entry),
                    youtube_url=entry.get("webpage_url")
                    or f"https://www.youtube.com/watch?v={video_id}",
                    score=cand_score,
                )
            )

        scored_candidates.sort(key=lambda c: c.score, reverse=True)
        best = scored_candidates[0]
        is_matched = best.score >= self.min_score

        return MatchResult(
            matched=is_matched,
            query=query,
            video_id=best.video_id if is_matched else None,
            youtube_url=best.youtube_url if is_matched else None,
            title=best.title if is_matched else None,
            channel=best.channel if is_matched else None,
            duration=best.duration if is_matched else None,
            thumbnail_url=best.thumbnail_url if is_matched else None,
            score=best.score,
            candidates=scored_candidates,
        )

    def match_tracks_batch(
        self,
        tracks: Sequence[Dict[str, Any]],
    ) -> List[MatchResult]:
        if not tracks:
            return []

        worker_count = min(self.max_workers, len(tracks))
        if worker_count <= 1:
            return [
                self.match_track(
                    title=t.get("title") or "",
                    artist=t.get("artist"),
                    duration=t.get("duration"),
                )
                for t in tracks
            ]

        def _match_one(track: Dict[str, Any]) -> MatchResult:
            return self.match_track(
                title=track.get("title") or "",
                artist=track.get("artist"),
                duration=track.get("duration"),
            )

        with ThreadPoolExecutor(max_workers=worker_count) as executor:
            return list(executor.map(_match_one, tracks))
