from urllib.parse import urlparse

from app.core.schemas import normalize_url
from app.core.security import host_matches_domain, validate_external_url
from app.providers.base import ImportProvider
from app.providers.spotify import SpotifyProvider
from app.providers.youtube import YoutubeProvider

YOUTUBE_DOMAINS = ("youtube.com", "youtu.be")
SPOTIFY_DOMAINS = ("spotify.com", "spotify.link", "spoti.fi")


class ProviderFactory:

    @staticmethod
    def get_provider(url: str) -> ImportProvider:
        cleaned = normalize_url(url)
        parsed_url = urlparse(cleaned)
        scheme = parsed_url.scheme.lower()
        hostname = parsed_url.hostname

        if scheme == "spotify" and cleaned.lower().startswith("spotify:"):
            return SpotifyProvider()

        valid, _ = validate_external_url(cleaned)
        if not valid:
            raise ValueError(f"Unknown provider: {url}")

        if host_matches_domain(hostname, YOUTUBE_DOMAINS):
            return YoutubeProvider()
        if host_matches_domain(hostname, SPOTIFY_DOMAINS):
            return SpotifyProvider()

        raise ValueError(f"Unknown provider: {url}")
