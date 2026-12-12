import re
from typing import Any, Dict, List
from urllib.parse import urlparse

import requests
import spotipy
from spotipy import SpotifyClientCredentials

from app.core.config import settings
from app.core.exceptions import (
    ExternalServiceException,
    ServiceConfigurationException,
)
from app.matching.service import YoutubeMatchingService
from app.providers.base import ImportProvider

_SHORT_DOMAINS = ("spotify.link", "spoti.fi")
_SPOTIFY_URI_RE = re.compile(r"^spotify:(track|playlist):([A-Za-z0-9]+)$")
_SPOTIFY_PATH_RE = re.compile(
    r"/(?:intl-[a-z-]+/)?(track|playlist)/([A-Za-z0-9]+)"
)


class SpotifyProvider(ImportProvider):
    def __init__(
        self,
        spotify_client: Any = None,
        matcher: YoutubeMatchingService | None = None,
    ):
        self._spotify = spotify_client
        self.matcher = matcher or YoutubeMatchingService()

    @property
    def spotify(self) -> Any:
        if self._spotify is None:
            client_id = settings.SPOTIPY_CLIENT_ID.strip()
            client_secret = settings.SPOTIPY_CLIENT_SECRET.strip()
            if not client_id or not client_secret:
                raise ServiceConfigurationException(
                    "Credenciais do Spotify (SPOTIPY_CLIENT_ID / "
                    "SPOTIPY_CLIENT_SECRET) não configuradas."
                )
            self._spotify = spotipy.Spotify(
                auth_manager=SpotifyClientCredentials(
                    client_id=client_id,
                    client_secret=client_secret,
                )
            )
        return self._spotify

    def validate_url(self, url: str) -> bool:
        cleaned = (url or "").strip()
        if not cleaned:
            return False
        if _SPOTIFY_URI_RE.match(cleaned):
            return True
        parsed = urlparse(cleaned)
        domain = parsed.netloc.lower()
        if any(short in domain for short in _SHORT_DOMAINS):
            return True
        if "spotify.com" in domain:
            return bool(_SPOTIFY_PATH_RE.search(parsed.path))
        return False

    @staticmethod
    def _resolve_short_link(url: str) -> str:
        parsed = urlparse(url.strip())
        domain = parsed.netloc.lower()
        if not any(short in domain for short in _SHORT_DOMAINS):
            return url.strip()

        timeout = settings.HTTP_TIMEOUT_SECONDS
        try:
            response = requests.head(
                url,
                allow_redirects=True,
                timeout=timeout,
            )
            if response.url and not any(
                short in urlparse(response.url).netloc.lower()
                for short in _SHORT_DOMAINS
            ):
                return response.url
        except requests.RequestException:
            pass

        try:
            with requests.get(
                url,
                allow_redirects=True,
                stream=True,
                timeout=timeout,
            ) as response:
                return response.url or url
        except requests.RequestException as exc:
            raise ExternalServiceException(
                f"Erro ao resolver link encurtado do Spotify: {exc}"
            ) from exc

    @staticmethod
    def _extract_spotify_id(url: str, expected_type: str) -> str:
        cleaned = url.strip()
        uri_match = _SPOTIFY_URI_RE.match(cleaned)
        if uri_match:
            res_type, res_id = uri_match.groups()
            if res_type != expected_type:
                raise ValueError(
                    f"URL do Spotify é '{res_type}', esperado '{expected_type}'."
                )
            return res_id

        parsed = urlparse(cleaned)
        path_match = _SPOTIFY_PATH_RE.search(parsed.path)
        if not path_match:
            raise ValueError(f"URL do Spotify inválida: {url}")

        res_type, res_id = path_match.groups()
        if res_type != expected_type:
            raise ValueError(
                f"URL do Spotify é '{res_type}', esperado '{expected_type}'."
            )
        return res_id

    @staticmethod
    def _format_spotify_track(track: Dict[str, Any]) -> Dict[str, Any]:
        artists = [
            a.get("name", "").strip()
            for a in (track.get("artists") or [])
            if isinstance(a, dict) and a.get("name")
        ]
        artist_str = ", ".join(artists) if artists else None

        duration_ms = track.get("duration_ms")
        duration_sec = (
            int(round(duration_ms / 1000))
            if isinstance(duration_ms, (int, float)) and duration_ms >= 0
            else None
        )

        images = (track.get("album") or {}).get("images") or []
        thumbnail_url = images[0].get("url") if images else None

        track_id = track.get("id")
        external_urls = track.get("external_urls") or {}
        original_url = external_urls.get("spotify") or (
            f"https://open.spotify.com/track/{track_id}" if track_id else None
        )

        return {
            "id": track_id,
            "title": track.get("name"),
            "artist": artist_str,
            "duration": duration_sec,
            "thumbnail_url": thumbnail_url,
            "original_url": original_url,
        }

    def extract_track(self, url: str) -> Dict[str, Any]:
        resolved_url = self._resolve_short_link(url)
        track_id = self._extract_spotify_id(resolved_url, "track")

        try:
            track = self.spotify.track(track_id)
        except Exception as exc:
            raise ExternalServiceException(
                f"Erro ao extrair faixa do Spotify: {exc}"
            ) from exc

        base_track = self._format_spotify_track(track)
        match = self.matcher.match_track(
            title=base_track["title"] or "",
            artist=base_track["artist"],
            duration=base_track["duration"],
        )

        return {
            **base_track,
            "source": "spotify",
            "source_url": match.youtube_url,
            "youtube_url": match.youtube_url,
            "video_id": match.video_id,
            "matched": match.matched,
            "match_score": match.score,
            "search_query": match.query,
        }

    def extract_playlist(self, url: str) -> Dict[str, Any]:
        resolved_url = self._resolve_short_link(url)
        playlist_id = self._extract_spotify_id(resolved_url, "playlist")

        try:
            playlist_data = self.spotify.playlist(playlist_id)
        except Exception as exc:
            raise ExternalServiceException(
                f"Erro ao extrair playlist do Spotify: {exc}"
            ) from exc

        raw_tracks: List[Dict[str, Any]] = []
        results = playlist_data.get("tracks")

        try:
            while results:
                for item in results.get("items") or []:
                    if not isinstance(item, dict):
                        continue
                    track = item.get("track")
                    if not isinstance(track, dict):
                        continue
                    if track.get("is_local"):
                        continue
                    track_type = track.get("type")
                    if track_type and track_type != "track":
                        continue
                    if not track.get("name") or not track.get("id"):
                        continue

                    raw_tracks.append(self._format_spotify_track(track))

                if results.get("next"):
                    results = self.spotify.next(results)
                else:
                    break
        except Exception as exc:
            raise ExternalServiceException(
                f"Erro ao paginar faixas da playlist do Spotify: {exc}"
            ) from exc

        matches = self.matcher.match_tracks_batch(raw_tracks)

        enriched_tracks: List[Dict[str, Any]] = []
        matched_count = 0
        for base_track, match in zip(raw_tracks, matches):
            if match.matched:
                matched_count += 1
            enriched_tracks.append(
                {
                    **base_track,
                    "source": "spotify",
                    "source_url": match.youtube_url,
                    "youtube_url": match.youtube_url,
                    "video_id": match.video_id,
                    "matched": match.matched,
                    "match_score": match.score,
                    "search_query": match.query,
                }
            )

        playlist_images = playlist_data.get("images") or []
        cover_url = (
            playlist_images[0].get("url")
            if playlist_images
            else (
                enriched_tracks[0].get("thumbnail_url")
                if enriched_tracks
                else None
            )
        )

        external_playlist_url = (
            (playlist_data.get("external_urls") or {}).get("spotify")
            or f"https://open.spotify.com/playlist/{playlist_id}"
        )

        return {
            "name": playlist_data.get("name") or "Playlist sem nome",
            "description": playlist_data.get("description") or "",
            "cover_url": cover_url,
            "source": "spotify",
            "source_url": external_playlist_url,
            "total_tracks": len(enriched_tracks),
            "matched_tracks": matched_count,
            "tracks": enriched_tracks,
        }
