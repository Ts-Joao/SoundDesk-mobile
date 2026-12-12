from concurrent.futures import ThreadPoolExecutor
from typing import Any, Dict, List, Sequence

import yt_dlp

from app.core.config import settings
from app.core.media_utils import extract_thumbnail, to_int_duration
from app.matching.schemas import MatchCandidate, MatchResult
from app.matching.strategies.base import MatchStrategy
from app.matching.strategies.title_artist import (
    TitleArtistDurationStrategy,
    normalize_text,
)

__all__ = ["YoutubeMatchingService", "normalize_text"]


class YoutubeMatchingService:
    """Searches YouTube via yt-dlp and ranks candidates for a track."""

    def __init__(
        self,
        max_results: int | None = None,
        max_workers: int | None = None,
        min_score: float | None = None,
        strategy: MatchStrategy | None = None,
    ):
        self.max_results = max_results or settings.MATCH_SEARCH_RESULTS
        self.max_workers = max_workers or settings.MATCH_MAX_WORKERS
        self.min_score = (
            settings.MATCH_MIN_SCORE if min_score is None else min_score
        )
        self.strategy = strategy or TitleArtistDurationStrategy()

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
        return TitleArtistDurationStrategy().score(
            target_title=target_title,
            target_artist=target_artist,
            target_duration=target_duration,
            candidate=candidate,
        )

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
            cand_score = self.strategy.score(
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
