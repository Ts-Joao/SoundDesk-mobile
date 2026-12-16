from urllib.parse import urlparse

from app.core.schemas import normalize_url
from app.providers.base import ImportProvider
from app.providers.spotify import SpotifyProvider
from app.providers.youtube import YoutubeProvider


class ProviderFactory:

    @staticmethod
    def get_provider(url: str) -> ImportProvider:
        cleaned = normalize_url(url)
        parsed_url = urlparse(cleaned)
        domain = parsed_url.netloc.lower()
        scheme = parsed_url.scheme.lower()

        if "youtube.com" in domain or "youtu.be" in domain:
            return YoutubeProvider()
        if (
            scheme == "spotify"
            or "spotify.com" in domain
            or "spotify.link" in domain
            or "spoti.fi" in domain
        ):
            return SpotifyProvider()

        raise ValueError(f"Unknown provider: {url}")
