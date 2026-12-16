from fastapi import APIRouter, Body, Depends, Query
from starlette import status

from app.core.config import settings
from app.core.schemas import UrlPayload, resolve_request_url
from app.core.security import rate_limit
from app.imports.schemas import PlaylistSchema, TrackSchema
from app.imports.service import ImportService

router = APIRouter(
    prefix="/imports",
    tags=["imports"],
    dependencies=[
        Depends(rate_limit("imports", lambda: settings.RATE_LIMIT_IMPORTS))
    ],
)


@router.post(
    "/playlist",
    status_code=status.HTTP_201_CREATED,
    response_model=PlaylistSchema,
)
def import_playlist(
    payload: UrlPayload | None = Body(default=None),
    url: str | None = Query(default=None),
) -> PlaylistSchema:
    target_url = resolve_request_url(payload, url)
    return ImportService.import_playlist(target_url)


@router.post(
    "/track",
    status_code=status.HTTP_201_CREATED,
    response_model=TrackSchema,
)
def import_track(
    payload: UrlPayload | None = Body(default=None),
    url: str | None = Query(default=None),
) -> TrackSchema:
    target_url = resolve_request_url(payload, url)
    return ImportService.import_track(target_url)
