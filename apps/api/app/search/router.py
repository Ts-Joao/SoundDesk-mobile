from fastapi import APIRouter, Query

from app.search.schemas import SearchResponse
from app.search.service import SearchService

router = APIRouter(prefix="/search", tags=["Search"])


@router.get("", response_model=SearchResponse)
def search(
    q: str = Query(..., min_length=1, description="Termo de busca"),
    limit: int = Query(default=10, ge=1, le=25),
) -> SearchResponse:
    return SearchService.search_youtube(query=q, limit=limit)
