from typing import Tuple

from app.core.exceptions import CustomException
from app.core.schemas import normalize_url
from app.imports.schemas import PlaylistSchema, TrackSchema
from app.providers.base import ImportProvider
from app.providers.factory import ProviderFactory


class ImportService:

    @staticmethod
    def _resolve_provider(
        url: str, resource_label: str
    ) -> Tuple[ImportProvider, str]:
        normalized = normalize_url(url)
        try:
            provider = ProviderFactory.get_provider(normalized)
        except ValueError as exc:
            raise CustomException(
                str(exc),
                status_code=400,
                code="UNSUPPORTED_URL",
            ) from exc

        if not provider.validate_url(normalized):
            raise CustomException(
                f"{resource_label} url {url} not supported",
                status_code=400,
                code="UNSUPPORTED_URL",
            )

        return provider, normalized

    @classmethod
    def import_playlist(cls, url: str) -> PlaylistSchema:
        provider, normalized = cls._resolve_provider(url, "Playlist")
        try:
            data = provider.extract_playlist(normalized)
        except ValueError as exc:
            raise CustomException(
                str(exc),
                status_code=400,
                code="PLAYLIST_EXTRACTION_ERROR",
            ) from exc

        return PlaylistSchema(**data)

    @classmethod
    def import_track(cls, url: str) -> TrackSchema:
        provider, normalized = cls._resolve_provider(url, "Track")
        try:
            data = provider.extract_track(normalized)
        except ValueError as exc:
            raise CustomException(
                str(exc),
                status_code=400,
                code="TRACK_EXTRACTION_ERROR",
            ) from exc

        return TrackSchema(**data)
