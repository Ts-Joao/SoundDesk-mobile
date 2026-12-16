from fastapi import APIRouter, Depends, Query

from app.core.config import settings
from app.core.security import rate_limit
from app.metadata.schemas import YoutubeMetadataResponse
from app.metadata.service import MetadataService

router = APIRouter(
    prefix="/metadata",
    tags=["Metadata"],
    dependencies=[
        Depends(rate_limit("metadata", lambda: settings.RATE_LIMIT_METADATA))
    ],
)


@router.get(
    "/youtube/{video_id}",
    response_model=YoutubeMetadataResponse,
)
def get_youtube_metadata(
    video_id: str,
    include_format: bool = Query(default=True),
) -> YoutubeMetadataResponse:
    return MetadataService.get_youtube_metadata(
        video_id=video_id,
        include_format=include_format,
    )
