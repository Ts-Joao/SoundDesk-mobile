import json
from unittest.mock import MagicMock, patch

from tests.conftest import asgi_request


def test_search_youtube_endpoint_returns_normalized_results():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {
        "entries": [
            {
                "id": "vid1",
                "title": "Daft Punk - Instant Crush",
                "channel": "Daft Punk",
                "duration": 337.2,
                "thumbnail": "https://i.ytimg.com/vi/vid1/hqdefault.jpg",
                "webpage_url": "https://www.youtube.com/watch?v=vid1",
            },
            {
                "id": None,
                "title": "Invalid Entry",
            },
        ]
    }

    with patch("app.search.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        status, _, body = asgi_request(
            "GET",
            "/api/search",
            query="q=instant+crush&limit=5",
        )

    assert status == 200
    data = json.loads(body)
    assert data["query"] == "instant crush"
    assert data["limit"] == 5
    assert data["total"] == 1
    assert data["results"][0]["video_id"] == "vid1"
    assert data["results"][0]["duration"] == 337
    assert (
        data["results"][0]["source_url"]
        == "https://www.youtube.com/watch?v=vid1"
    )


def test_metadata_youtube_endpoint_returns_metadata_and_format():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {
        "id": "dQw4w9WgXcQ",
        "title": "Song Title",
        "channel": "Artist - Topic",
        "duration": 213.4,
        "thumbnail": "https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg",
        "webpage_url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
        "url": "https://rr1---sn.googlevideo.com/videoplayback?id=dQw4w9WgXcQ",
        "ext": "m4a",
        "acodec": "mp4a.40.2",
        "abr": 128.0,
        "filesize": 3456789,
        "http_headers": {"User-Agent": "Mozilla/5.0"},
    }

    with patch("app.metadata.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        status, _, body = asgi_request(
            "GET",
            "/api/metadata/youtube/dQw4w9WgXcQ",
        )

    assert status == 200
    data = json.loads(body)
    assert data["video_id"] == "dQw4w9WgXcQ"
    assert data["title"] == "Song Title"
    assert data["artist"] == "Artist - Topic"
    assert data["duration"] == 213
    assert data["source_url"] == "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
    assert (
        data["format"]["stream_url"]
        == "https://rr1---sn.googlevideo.com/videoplayback?id=dQw4w9WgXcQ"
    )
    assert data["format"]["ext"] == "m4a"


def test_metadata_youtube_handles_unavailable_video():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.side_effect = RuntimeError(
        "ERROR: Video unavailable"
    )

    with patch("app.metadata.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        status, _, body = asgi_request(
            "GET",
            "/api/metadata/youtube/dQw4w9WgXcQ",
        )

    assert status == 404
    data = json.loads(body)
    assert data["success"] is False
    assert data["error"]["code"] == "NOT_FOUND"


def test_metadata_youtube_rejects_invalid_video_id():
    status, _, body = asgi_request(
        "GET",
        "/api/metadata/youtube/bad!id",
    )

    assert status == 422
    data = json.loads(body)
    assert data["success"] is False
    assert data["error"]["code"] == "VALIDATION_ERROR"
