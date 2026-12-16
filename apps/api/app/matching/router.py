from fastapi import APIRouter

from app.matching.schemas import MatchRequest, MatchResult
from app.matching.service import YoutubeMatchingService

router = APIRouter(prefix="/matching", tags=["Matching"])


@router.post("", response_model=MatchResult)
def match_track(payload: MatchRequest) -> MatchResult:
    service = YoutubeMatchingService()
    return service.match_track(
        title=payload.title,
        artist=payload.artist,
        duration=payload.duration,
    )
