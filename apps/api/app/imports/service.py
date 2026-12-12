from app.core.exceptions import CustomException, ResourceNotFoundException
from app.imports.schemas import PlaylistSchema, TrackSchema
from app.providers.factory import ProviderFactory


class ImportService:

    @staticmethod
    def import_playlist(url: str) -> PlaylistSchema:
        try:
            provider = ProviderFactory.get_provider(url)
        except ValueError as exc:
            raise ResourceNotFoundException(str(exc)) from exc

        if not provider.validate_url(url):
            raise ResourceNotFoundException(
                f"Playlist url {url} not supported"
            )

        try:
            data = provider.extract_playlist(url)
        except ValueError as exc:
            raise CustomException(
                str(exc),
                status_code=400,
                code="PLAYLIST_EXTRACTION_ERROR",
            ) from exc

        return PlaylistSchema(**data)

    @staticmethod
    def import_track(url: str) -> TrackSchema:
        try:
            provider = ProviderFactory.get_provider(url)
        except ValueError as exc:
            raise ResourceNotFoundException(str(exc)) from exc

        if not provider.validate_url(url):
            raise ResourceNotFoundException(
                f"Track url {url} not supported"
            )

        try:
            data = provider.extract_track(url)
        except ValueError as exc:
            raise CustomException(
                str(exc),
                status_code=400,
                code="TRACK_EXTRACTION_ERROR",
            ) from exc

        return TrackSchema(**data)
