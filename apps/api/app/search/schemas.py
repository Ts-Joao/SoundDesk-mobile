from typing import List

from pydantic import BaseModel, Field


class SearchTrackItem(BaseModel):
    video_id: str
    title: str
    artist: str | None = None
    duration: int | None = None
    thumbnail_url: str | None = None
    source_url: str


class SearchResponse(BaseModel):
    query: str
    limit: int
    total: int
    results: List[SearchTrackItem] = Field(default_factory=list)
