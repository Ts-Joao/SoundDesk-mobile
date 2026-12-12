from typing import List

from pydantic import BaseModel


class TrackSchema(BaseModel):
    id: str | None = None
    title: str | None = None
    artist: str | None = None
    duration: int | None = None
    thumbnail_url: str | None = None
    source: str | None = None
    source_url: str | None = None
    original_url: str | None = None
    youtube_url: str | None = None
    video_id: str | None = None
    matched: bool = True
    match_score: float | None = None
    search_query: str | None = None


class PlaylistSchema(BaseModel):
    name: str | None = None
    description: str | None = None
    cover_url: str | None = None
    source: str | None = None
    source_url: str | None = None
    total_tracks: int = 0
    matched_tracks: int = 0
    tracks: List[TrackSchema]
