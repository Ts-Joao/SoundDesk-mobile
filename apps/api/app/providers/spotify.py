import json
import re
from typing import Any, Dict, List
from urllib.parse import urlparse

import requests

from app.core.config import settings
from app.core.exceptions import (
    CustomException,
    ExternalServiceException,
    ResourceNotFoundException,
)
from app.core.media_utils import to_int_duration
from app.core.schemas import normalize_url
from app.core.security import host_matches_domain, validate_external_url
from app.matching.service import YoutubeMatchingService
from app.providers.base import ImportProvider

_SHORT_DOMAINS = ("spotify.link", "spoti.fi")
_ALLOWED_SPOTIFY_DOMAINS = ("spotify.com", "spotify.link", "spoti.fi")
_SPOTIFY_URI_RE = re.compile(r"^spotify:(track|playlist):([A-Za-z0-9]+)$")
_SPOTIFY_PATH_RE = re.compile(
    r"/(?:intl-[a-z0-9-]+/)?(track|playlist)/([A-Za-z0-9]+)"
)
_EMBED_SCRIPT_RE = re.compile(
    r'<script\s+id="(?:resource|__NEXT_DATA__|session)"\s+'
    r'type="application/json">(.*?)</script>',
    re.DOTALL,
)


class SpotifyHttpClient:
    """HTTP client for resolving short links and fetching Spotify Embed."""

    def __init__(self, session: requests.Session | None = None):
        self.session = session or requests.Session()
        self.session.headers.update(
            {
                "User-Agent": (
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                    "AppleWebKit/537.36 (KHTML, like Gecko) "
                    "Chrome/120.0.0.0 Safari/537.36"
                ),
                "Accept-Language": "pt-BR,pt;q=0.9,en-US;q=0.8,en;q=0.7",
            }
        )

    def resolve_short_link(self, url: str) -> str:
        normalized = normalize_url(url)
        if _SPOTIFY_URI_RE.match(normalized):
            return normalized

        valid, reason = validate_external_url(
            normalized, allowed_domains=_ALLOWED_SPOTIFY_DOMAINS
        )
        if not valid:
            raise CustomException(reason, status_code=400, code="UNSUPPORTED_URL")

        hostname = urlparse(normalized).hostname
        if not host_matches_domain(hostname, _SHORT_DOMAINS):
            return normalized

        timeout = settings.HTTP_TIMEOUT_SECONDS
        final_url = ""
        try:
            response = self.session.head(
                normalized,
                allow_redirects=True,
                timeout=timeout,
            )
            if response.url and not host_matches_domain(
                urlparse(response.url).hostname, _SHORT_DOMAINS
            ):
                final_url = response.url
        except requests.RequestException:
            pass

        if not final_url:
            try:
                with self.session.get(
                    normalized,
                    allow_redirects=True,
                    stream=True,
                    timeout=timeout,
                ) as response:
                    final_url = response.url or normalized
            except requests.RequestException as exc:
                raise ExternalServiceException(
                    f"Erro ao resolver link encurtado do Spotify: {exc}"
                ) from exc

        valid_target, target_reason = validate_external_url(
            final_url, allowed_domains=("spotify.com",)
        )
        if not valid_target:
            raise CustomException(
                f"Redirecionamento inválido do Spotify: {target_reason}",
                status_code=400,
                code="UNSUPPORTED_URL",
            )
        return final_url

    def fetch_embed_html(self, resource_type: str, resource_id: str) -> str:
        embed_url = f"https://open.spotify.com/embed/{resource_type}/{resource_id}"
        try:
            response = self.session.get(
                embed_url,
                timeout=settings.HTTP_TIMEOUT_SECONDS,
            )
        except requests.RequestException as exc:
            raise ExternalServiceException(
                f"Erro ao acessar Spotify Embed: {exc}"
            ) from exc

        if response.status_code == 404:
            raise ResourceNotFoundException(
                f"{resource_type.capitalize()} não encontrada no Spotify."
            )
        if response.status_code != 200:
            raise ExternalServiceException(
                f"Falha ao acessar Spotify Embed (Status {response.status_code})."
            )
        return response.text


class SpotifyProvider(ImportProvider):
    """Extracts Spotify playlists/tracks via Embed and matches on YouTube."""

    def __init__(
        self,
        http_client: SpotifyHttpClient | None = None,
        matcher: YoutubeMatchingService | None = None,
    ):
        self.client = http_client or SpotifyHttpClient()
        self.matcher = matcher or YoutubeMatchingService()

    def validate_url(self, url: str) -> bool:
        cleaned = normalize_url(url)
        if not cleaned:
            return False
        if _SPOTIFY_URI_RE.match(cleaned):
            return True
        valid, _ = validate_external_url(
            cleaned, allowed_domains=_ALLOWED_SPOTIFY_DOMAINS
        )
        if not valid:
            return False
        parsed = urlparse(cleaned)
        if host_matches_domain(parsed.hostname, _SHORT_DOMAINS):
            return True
        return bool(_SPOTIFY_PATH_RE.search(parsed.path))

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
    def _parse_embed_entity(html_content: str) -> Dict[str, Any]:
        match = _EMBED_SCRIPT_RE.search(html_content)
        if not match:
            raise ExternalServiceException(
                "Não foi possível processar os metadados do Spotify Embed."
            )
        try:
            data = json.loads(match.group(1))
        except json.JSONDecodeError as exc:
            raise ExternalServiceException(
                "Erro ao decodificar os dados JSON do Spotify Embed."
            ) from exc

        if "props" in data:
            return (
                data.get("props", {})
                .get("pageProps", {})
                .get("state", {})
                .get("data", {})
                .get("entity", {})
            )
        return data

    @staticmethod
    def _extract_cover(
        entity: Dict[str, Any],
        fallback: str | None = None,
    ) -> str | None:
        cover_sources = (
            entity.get("coverArt") or entity.get("coverart") or {}
        ).get("sources") or []
        if cover_sources and isinstance(cover_sources[0], dict):
            if cover_sources[0].get("url"):
                return cover_sources[0]["url"]

        visual_images = (entity.get("visualIdentity") or {}).get("image") or []
        valid_images = [
            img
            for img in visual_images
            if isinstance(img, dict) and img.get("url")
        ]
        if valid_images:
            best = max(
                valid_images,
                key=lambda img: img.get("maxWidth") or 0,
            )
            return best["url"]

        return entity.get("displayImage") or fallback

    @staticmethod
    def _extract_artists(item: Dict[str, Any]) -> str | None:
        artists = item.get("artists")
        if isinstance(artists, list) and artists:
            names = [
                a.get("name", "").strip()
                for a in artists
                if isinstance(a, dict) and a.get("name")
            ]
            if names:
                return ", ".join(names)

        subtitle = item.get("subtitle")
        if isinstance(subtitle, str) and subtitle.strip():
            # Spotify embed separates artists using non-breaking spaces.
            return re.sub(r"\s+", " ", subtitle.replace("\xa0", " ")).strip()

        return None

    @classmethod
    def _format_embed_track(
        cls,
        item: Dict[str, Any],
        fallback_cover: str | None = None,
    ) -> Dict[str, Any] | None:
        title = item.get("title") or item.get("name")
        if not title:
            return None

        raw_uri = item.get("uri") or ""
        track_id = item.get("id") or (
            raw_uri.split(":")[-1] if ":" in raw_uri else None
        )
        duration_ms = item.get("duration")
        duration_sec = (
            to_int_duration(duration_ms / 1000)
            if isinstance(duration_ms, (int, float)) and duration_ms >= 0
            else None
        )
        original_url = (
            f"https://open.spotify.com/track/{track_id}" if track_id else None
        )

        return {
            "id": track_id,
            "title": title,
            "artist": cls._extract_artists(item),
            "duration": duration_sec,
            "thumbnail_url": cls._extract_cover(item, fallback=fallback_cover),
            "original_url": original_url,
        }

    @staticmethod
    def _enrich_with_match(
        base_track: Dict[str, Any],
        match: Any,
    ) -> Dict[str, Any]:
        # Prefer the song's own thumbnail from yt-dlp over any playlist fallback.
        thumbnail_url = (
            getattr(match, "thumbnail_url", None)
            or base_track.get("thumbnail_url")
        )
        return {
            **base_track,
            "thumbnail_url": thumbnail_url,
            "source": "spotify",
            "source_url": match.youtube_url,
            "youtube_url": match.youtube_url,
            "video_id": match.video_id,
            "matched": match.matched,
            "match_score": match.score,
            "search_query": match.query,
        }

    def extract_track(self, url: str) -> Dict[str, Any]:
        resolved_url = self.client.resolve_short_link(url)
        track_id = self._extract_spotify_id(resolved_url, "track")
        html_content = self.client.fetch_embed_html("track", track_id)
        entity = self._parse_embed_entity(html_content)

        base_track = self._format_embed_track(entity)
        if not base_track:
            raise ResourceNotFoundException(
                "Faixa não encontrada no Spotify Embed."
            )

        if not base_track["id"]:
            base_track["id"] = track_id
            base_track["original_url"] = (
                f"https://open.spotify.com/track/{track_id}"
            )

        match = self.matcher.match_track(
            title=base_track["title"] or "",
            artist=base_track["artist"],
            duration=base_track["duration"],
        )

        return self._enrich_with_match(base_track, match)

    def extract_playlist(self, url: str) -> Dict[str, Any]:
        resolved_url = self.client.resolve_short_link(url)
        playlist_id = self._extract_spotify_id(resolved_url, "playlist")
        html_content = self.client.fetch_embed_html("playlist", playlist_id)
        entity = self._parse_embed_entity(html_content)

        playlist_title = (
            entity.get("title") or entity.get("name") or "Playlist sem nome"
        )
        playlist_desc = entity.get("description") or ""
        cover_url = self._extract_cover(entity)

        raw_items = entity.get("tracks") or entity.get("trackList") or []
        max_tracks = settings.IMPORT_MAX_PLAYLIST_TRACKS
        raw_tracks: List[Dict[str, Any]] = []
        for item in raw_items:
            if not isinstance(item, dict):
                continue
            formatted = self._format_embed_track(item)
            if formatted:
                raw_tracks.append(formatted)
                if len(raw_tracks) >= max_tracks:
                    break

        matches = self.matcher.match_tracks_batch(raw_tracks)

        enriched_tracks: List[Dict[str, Any]] = []
        matched_count = 0
        for base_track, match in zip(raw_tracks, matches):
            if match.matched:
                matched_count += 1
            enriched_tracks.append(self._enrich_with_match(base_track, match))

        if not cover_url and enriched_tracks:
            cover_url = enriched_tracks[0].get("thumbnail_url")

        return {
            "name": playlist_title,
            "description": playlist_desc,
            "cover_url": cover_url,
            "source": "spotify",
            "source_url": f"https://open.spotify.com/playlist/{playlist_id}",
            "total_tracks": len(enriched_tracks),
            "matched_tracks": matched_count,
            "tracks": enriched_tracks,
        }
