from typing import List

import yt_dlp

from app.core.exceptions import CustomException, ExternalServiceException
from app.core.media_utils import extract_thumbnail, to_int_duration
from app.search.schemas import SearchResponse, SearchTrackItem


class SearchService:
    """External YouTube search via yt-dlp."""

    @staticmethod
    def search_youtube(query: str, limit: int = 10) -> SearchResponse:
        cleaned = (query or "").strip()
        if not cleaned:
            raise CustomException(
                message="O parâmetro de busca 'q' não pode ser vazio.",
                status_code=422,
                code="VALIDATION_ERROR",
            )

        ydl_opts = {
            "quiet": True,
            "no_warnings": True,
            "extract_flat": True,
            "skip_download": True,
            "ignoreerrors": True,
        }

        try:
            with yt_dlp.YoutubeDL(ydl_opts) as ydl:
                info = ydl.extract_info(
                    f"ytsearch{limit}:{cleaned}",
                    download=False,
                )
        except Exception as exc:
            raise ExternalServiceException(
                f"Erro ao realizar busca no YouTube: {exc}"
            ) from exc

        entries = (info or {}).get("entries") or []
        results: List[SearchTrackItem] = []

        for entry in entries:
            if not isinstance(entry, dict):
                continue
            video_id = entry.get("id")
            title = entry.get("title")
            if not video_id or not title:
                continue

            results.append(
                SearchTrackItem(
                    video_id=str(video_id),
                    title=title,
                    artist=entry.get("channel") or entry.get("uploader"),
                    duration=to_int_duration(entry.get("duration")),
                    thumbnail_url=extract_thumbnail(entry),
                    source_url=entry.get("webpage_url")
                    or f"https://www.youtube.com/watch?v={video_id}",
                )
            )

        return SearchResponse(
            query=cleaned,
            limit=limit,
            total=len(results),
            results=results,
        )
