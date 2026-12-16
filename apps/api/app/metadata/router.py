from fastapi import APIRouter, Query

from app.metadata.schemas import YoutubeMetadataResponse
from app.metadata.service import MetadataService

router = APIRouter(prefix="/metadata", tags=["Metadata"])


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
