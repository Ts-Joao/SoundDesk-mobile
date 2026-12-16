from fastapi import APIRouter, Depends

from app.core.config import settings
from app.core.security import rate_limit
from app.matching.schemas import MatchRequest, MatchResult
from app.matching.service import YoutubeMatchingService

router = APIRouter(
    prefix="/matching",
    tags=["Matching"],
    dependencies=[
        Depends(rate_limit("matching", lambda: settings.RATE_LIMIT_MATCHING))
    ],
)


@router.post("", response_model=MatchResult)
def match_track(payload: MatchRequest) -> MatchResult:
    service = YoutubeMatchingService()
    return service.match_track(
        title=payload.title,
        artist=payload.artist,
        duration=payload.duration,
    )
