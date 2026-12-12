from typing import Any, Dict


def to_int_duration(value: Any) -> int | None:
    """Convert duration value to non-negative integer seconds."""
    if value is None:
        return None
    try:
        seconds = int(round(float(value)))
        return seconds if seconds >= 0 else None
    except (TypeError, ValueError):
        return None


def extract_thumbnail(data: Dict[str, Any]) -> str | None:
    """Extract best thumbnail URL from yt-dlp info dict."""
    thumbnail = data.get("thumbnail")
    if not thumbnail and isinstance(data.get("thumbnails"), list):
        thumbnails = data["thumbnails"]
        if thumbnails:
            thumbnail = thumbnails[-1].get("url")
    if not thumbnail and data.get("id"):
        thumbnail = f"https://i.ytimg.com/vi/{data['id']}/hqdefault.jpg"
    return thumbnail


def pick_audio_format(info: Dict[str, Any]) -> Dict[str, Any]:
    """Select the best audio-only stream metadata from yt-dlp extract_info."""
    if info.get("url"):
        return info

    requested = info.get("requested_downloads") or info.get("requested_formats")
    if isinstance(requested, list):
        for fmt in requested:
            if (
                isinstance(fmt, dict)
                and fmt.get("url")
                and fmt.get("acodec") != "none"
            ):
                return fmt

    formats = info.get("formats") or []
    audio_only = [
        f
        for f in formats
        if isinstance(f, dict)
        and f.get("url")
        and f.get("acodec") not in (None, "none")
        and f.get("vcodec") in (None, "none")
    ]
    if audio_only:
        audio_only.sort(key=lambda f: f.get("abr") or 0, reverse=True)
        return audio_only[0]

    any_with_audio = [
        f
        for f in formats
        if isinstance(f, dict)
        and f.get("url")
        and f.get("acodec") not in (None, "none")
    ]
    if any_with_audio:
        return any_with_audio[-1]

    return {}
