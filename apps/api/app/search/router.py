from fastapi import APIRouter, Depends, Query

from app.core.config import settings
from app.core.security import rate_limit
from app.search.schemas import SearchResponse
from app.search.service import SearchService

router = APIRouter(
    prefix="/search",
    tags=["Search"],
    dependencies=[
        Depends(rate_limit("search", lambda: settings.RATE_LIMIT_SEARCH))
    ],
)


@router.get("", response_model=SearchResponse)
def search(
    q: str = Query(
        ...,
        min_length=1,
        max_length=200,
        description="Termo de busca",
    ),
    limit: int = Query(default=10, ge=1, le=25),
) -> SearchResponse:
    return SearchService.search_youtube(query=q, limit=limit)
