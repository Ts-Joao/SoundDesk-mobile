import json
from unittest.mock import MagicMock, patch

from app.matching.schemas import MatchResult
from app.providers.spotify import SpotifyProvider
from app.providers.youtube import YoutubeProvider
from tests.conftest import asgi_request


def test_spotify_extract_track_and_import_track_endpoint():
    mock_spotify = MagicMock()
    mock_spotify.track.return_value = {
        "id": "sp_track_1",
        "name": "Starlight",
        "artists": [{"name": "Muse"}],
        "duration_ms": 239800,
        "album": {"images": [{"url": "https://i.scdn.co/starlight.jpg"}]},
        "external_urls": {"spotify": "https://open.spotify.com/track/sp_track_1"},
    }

    mock_matcher = MagicMock()
    mock_matcher.match_track.return_value = MatchResult(
        matched=True,
        query="Muse - Starlight",
        video_id="yt_starlight",
        youtube_url="https://www.youtube.com/watch?v=yt_starlight",
        score=0.95,
    )

    provider = SpotifyProvider(spotify_client=mock_spotify, matcher=mock_matcher)
    with patch(
        "app.imports.service.ProviderFactory.get_provider",
        return_value=provider,
    ):
        status, _, body = asgi_request(
            "POST",
            "/api/imports/track",
            query="url=https://open.spotify.com/track/sp_track_1",
        )

    assert status == 201
    data = json.loads(body)
    assert data["title"] == "Starlight"
    assert data["artist"] == "Muse"
    assert data["duration"] == 240
    assert data["youtube_url"] == "https://www.youtube.com/watch?v=yt_starlight"
    assert data["matched"] is True


def test_youtube_provider_playlist_filters_unavailable_videos():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {
        "title": "YT Mix",
        "description": "Desc",
        "webpage_url": "https://www.youtube.com/playlist?list=PL1",
        "entries": [
            {
                "id": "v1",
                "title": "Valid Song",
                "channel": "Artist",
                "duration": 180.6,
            },
            {
                "id": "v2",
                "title": "[Private video]",
            },
            {
                "id": "v3",
                "title": "Members Only",
                "availability": "subscriber_only",
            },
        ],
    }

    with patch("app.providers.youtube.yt_dlp.YoutubeDL", return_value=mock_ydl):
        result = YoutubeProvider().extract_playlist(
            "https://www.youtube.com/playlist?list=PL1"
        )

    assert result["name"] == "YT Mix"
    assert result["total_tracks"] == 1
    assert result["tracks"][0]["duration"] == 181
    assert (
        result["tracks"][0]["source_url"]
        == "https://www.youtube.com/watch?v=v1"
    )
