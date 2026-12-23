import os
import re
import shutil
import tempfile
from pathlib import Path
from typing import Optional

import yt_dlp

from app.core.config import settings
from app.core.exceptions import (
    CustomException,
    ExternalServiceException,
    ResourceNotFoundException,
)
from app.core.media_utils import (
    extract_thumbnail,
    pick_audio_format,
    to_int_duration,
)
from app.metadata.schemas import AudioFormatInfo, YoutubeMetadataResponse

_VIDEO_ID_RE = re.compile(r"^[A-Za-z0-9_-]{6,20}$")
_UNAVAILABLE_MARKERS = (
    "unavailable",
    "private video",
    "removed",
    "does not exist",
    "not available",
)


class MetadataService:
    """Extracts YouTube track metadata and audio format info via yt-dlp."""

    @staticmethod
    def get_youtube_metadata(
        video_id: str,
        include_format: bool = True,
    ) -> YoutubeMetadataResponse:
        cleaned_id = (video_id or "").strip()
        if not _VIDEO_ID_RE.match(cleaned_id):
            raise CustomException(
                message=f"video_id do YouTube inválido: {video_id}",
                status_code=422,
                code="VALIDATION_ERROR",
            )

        watch_url = f"https://www.youtube.com/watch?v={cleaned_id}"
        ydl_opts = {
            "quiet": True,
            "no_warnings": True,
            "skip_download": True,
            "format": "bestaudio/best",
            "socket_timeout": settings.YTDLP_TIMEOUT_SECONDS,
        }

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
                ydl_opts["cookiefile"] = tmp_cookie_path

            with yt_dlp.YoutubeDL(ydl_opts) as ydl:
                info = ydl.extract_info(watch_url, download=False)
        except Exception as exc:
            msg_lower = str(exc).lower()
            if any(marker in msg_lower for marker in _UNAVAILABLE_MARKERS):
                raise ResourceNotFoundException(
                    f"Vídeo indisponível ou não encontrado: {cleaned_id}"
                ) from exc
            raise ExternalServiceException(
                f"Erro ao obter metadata do YouTube: {exc}"
            ) from exc
        finally:
            if tmp_cookie_path and os.path.exists(tmp_cookie_path):
                try:
                    os.remove(tmp_cookie_path)
                except OSError:
                    pass

        if not info or not isinstance(info, dict):
            raise ResourceNotFoundException(
                f"Vídeo não encontrado: {cleaned_id}"
            )

        availability = (info.get("availability") or "").lower()
        if availability in (
            "private",
            "subscriber_only",
            "needs_auth",
            "unlisted_only",
        ):
            raise ResourceNotFoundException(
                f"Vídeo indisponível ({availability}): {cleaned_id}"
            )

        audio_format = None
        if include_format:
            selected = pick_audio_format(info)
            if selected.get("url"):
                audio_format = AudioFormatInfo(
                    stream_url=selected["url"],
                    ext=selected.get("ext") or info.get("ext"),
                    acodec=selected.get("acodec") or info.get("acodec"),
                    abr=selected.get("abr") or info.get("abr"),
                    filesize=selected.get("filesize")
                    or selected.get("filesize_approx")
                    or info.get("filesize")
                    or info.get("filesize_approx"),
                    http_headers={
                        str(k): str(v)
                        for k, v in (
                            selected.get("http_headers")
                            or info.get("http_headers")
                            or {}
                        ).items()
                    },
                )

        return YoutubeMetadataResponse(
            video_id=info.get("id") or cleaned_id,
            title=info.get("title"),
            artist=info.get("artist")
            or info.get("channel")
            or info.get("uploader"),
            duration=to_int_duration(info.get("duration")),
            thumbnail_url=extract_thumbnail(info),
            source_url=info.get("webpage_url") or watch_url,
            format=audio_format,
        )
