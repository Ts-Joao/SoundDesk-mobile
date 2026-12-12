from typing import Dict

from pydantic import BaseModel, Field


class AudioFormatInfo(BaseModel):
    stream_url: str
    ext: str | None = None
    acodec: str | None = None
    abr: float | None = None
    filesize: int | None = None
    http_headers: Dict[str, str] = Field(default_factory=dict)


class YoutubeMetadataResponse(BaseModel):
    video_id: str
    title: str | None = None
    artist: str | None = None
    duration: int | None = None
    thumbnail_url: str | None = None
    source_url: str
    format: AudioFormatInfo | None = None
