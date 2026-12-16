from typing import List

from pydantic import BaseModel, Field


class MatchRequest(BaseModel):
    title: str = Field(..., min_length=1, max_length=300)
    artist: str | None = Field(default=None, max_length=300)
    duration: int | None = Field(default=None, ge=0, le=86400)


class MatchCandidate(BaseModel):
    video_id: str
    title: str
    channel: str | None = None
    duration: int | None = None
    thumbnail_url: str | None = None
    youtube_url: str
    score: float


class MatchResult(BaseModel):
    matched: bool
    query: str
    video_id: str | None = None
    youtube_url: str | None = None
    title: str | None = None
    channel: str | None = None
    duration: int | None = None
    thumbnail_url: str | None = None
    score: float = 0.0
    candidates: List[MatchCandidate] = Field(default_factory=list)
    error: str | None = None
