from fastapi import APIRouter, Body, Query
from starlette import status

from app.core.schemas import UrlPayload, resolve_request_url
from app.imports.schemas import PlaylistSchema, TrackSchema
from app.imports.service import ImportService

router = APIRouter(prefix="/imports", tags=["imports"])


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
