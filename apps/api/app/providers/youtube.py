import os
import shutil
import tempfile
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Dict, Iterator, Optional
from urllib.parse import urlparse

import yt_dlp

from app.core.config import settings
from app.core.media_utils import extract_thumbnail, to_int_duration
from app.core.schemas import normalize_url
from app.core.security import validate_external_url
from app.providers.base import ImportProvider

_YOUTUBE_DOMAINS = ("youtube.com", "youtu.be")


class YoutubeProvider(ImportProvider):
    def __init__(self):
        self.ydl_opts = {
            "quiet": True,
            "skip_download": True,
            "no_warnings": True,
            "extract_flat": False,
            "socket_timeout": settings.YTDLP_TIMEOUT_SECONDS,
        }

    @contextmanager
    def _ydl_opts_with_cookies(
        self, extra_opts: Optional[Dict[str, Any]] = None
    ) -> Iterator[Dict[str, Any]]:
        opts = self.ydl_opts.copy()
        if extra_opts:
            opts.update(extra_opts)

        cookies_src = os.getenv("YTDLP_COOKIES_PATH", "").strip()
        tmp_cookie_path: Optional[str] = None

        try:
            if cookies_src and Path(cookies_src).is_file():
                with tempfile.NamedTemporaryFile(
                    mode="wb", suffix=".txt", delete=False
                ) as tmp:
                    tmp_cookie_path = tmp.name
                shutil.copyfile(cookies_src, tmp_cookie_path)
                os.chmod(tmp_cookie_path, 0o600)
                opts["cookiefile"] = tmp_cookie_path

            yield opts
        finally:
            if tmp_cookie_path and os.path.exists(tmp_cookie_path):
                try:
                    os.remove(tmp_cookie_path)
                except OSError:
                    pass

    def validate_url(self, url: str) -> bool:
        cleaned = normalize_url(url)
        valid, _ = validate_external_url(
            cleaned, allowed_domains=_YOUTUBE_DOMAINS
        )
        if not valid:
            return False
        parsed = urlparse(cleaned)
        host = (parsed.hostname or "").lower()
        if host == "youtu.be":
            return len(parsed.path.strip("/")) > 0
        return (
            "v=" in parsed.query
            or "list=" in parsed.query
            or "/shorts/" in parsed.path
            or "/watch" in parsed.path
            or "/playlist" in parsed.path
        )

    def extract_track(self, url: str) -> Dict[str, Any]:
        try:
            with self._ydl_opts_with_cookies() as opts:
                with yt_dlp.YoutubeDL(opts) as ydl:
                    info = ydl.extract_info(url, download=False)
                    return self._format_track_data(info)
        except Exception as e:
            raise ValueError(f"Error while extracting track: {str(e)}")

    def extract_playlist(self, url: str) -> Dict[str, Any]:
        try:
            with self._ydl_opts_with_cookies(
                {"extract_flat": True, "ignoreerrors": True}
            ) as opts:
                with yt_dlp.YoutubeDL(opts) as ydl:
                    playlist_info = ydl.extract_info(url, download=False)

                    if not playlist_info or "entries" not in playlist_info:
                        raise ValueError(
                            "Não foi possível extrair os dados da playlist."
                        )

                    max_tracks = settings.IMPORT_MAX_PLAYLIST_TRACKS
                    tracks = []
                    for track in playlist_info.get("entries", []):
                        if not track or not isinstance(track, dict):
                            continue

                        title = track.get("title", "")
                        track_id = track.get("id")
                        availability = track.get("availability")

                        if not title or not track_id:
                            continue
                        if title in [
                            "[Private video]",
                            "[Deleted video]",
                            "[Unavailable video]",
                        ]:
                            continue
                        if (
                            "private" in title.lower()
                            or "deleted" in title.lower()
                            or "unavailable" in title.lower()
                        ):
                            continue
                        if availability in [
                            "private",
                            "subscriber_only",
                            "needs_auth",
                            "unlisted_only",
                        ]:
                            continue

                        formatted_track = self._format_track_data(track)
                        if formatted_track:
                            tracks.append(formatted_track)
                            if len(tracks) >= max_tracks:
                                break

                    cover_url = extract_thumbnail(playlist_info) or (
                        tracks[0].get("thumbnail_url") if tracks else None
                    )

                    return {
                        "name": playlist_info.get("title") or "Playlist sem nome",
                        "description": playlist_info.get("description") or "",
                        "cover_url": cover_url,
                        "source": "youtube",
                        "source_url": playlist_info.get("webpage_url") or url,
                        "total_tracks": len(tracks),
                        "matched_tracks": len(tracks),
                        "tracks": tracks,
                    }

        except Exception as e:
            raise ValueError(f"Error while extracting playlist: {str(e)}")

    @staticmethod
    def _format_track_data(data: Dict) -> Dict[str, Any]:
        video_id = data.get("id")
        watch_url = (
            data.get("webpage_url")
            or f"https://www.youtube.com/watch?v={video_id}"
        )
        return {
            "id": video_id,
            "title": data.get("title"),
            "artist": data.get("channel") or data.get("uploader"),
            "duration": to_int_duration(data.get("duration")),
            "thumbnail_url": extract_thumbnail(data),
            "source": "youtube",
            "source_url": watch_url,
            "original_url": watch_url,
            "youtube_url": watch_url,
            "video_id": video_id,
            "matched": bool(video_id),
            "match_score": 1.0 if video_id else 0.0,
            "url": watch_url,
            "download_info": {
                "extractor": data.get("extractor"),
            },
        }
