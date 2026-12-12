import json
from unittest.mock import MagicMock, patch

import pytest

from app.core.exceptions import ServiceConfigurationException
from app.matching.schemas import MatchResult
from app.providers.factory import ProviderFactory
from app.providers.spotify import SpotifyProvider
from tests.conftest import asgi_request


def test_provider_factory_routes_spotify_variants():
    assert isinstance(
        ProviderFactory.get_provider(
            "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        ),
        SpotifyProvider,
    )
    assert isinstance(
        ProviderFactory.get_provider("https://spotify.link/abc123"),
        SpotifyProvider,
    )
    assert isinstance(
        ProviderFactory.get_provider("spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"),
        SpotifyProvider,
    )
    with pytest.raises(ValueError):
        ProviderFactory.get_provider("https://example.com/music")


def test_spotify_provider_missing_credentials_raises_config_error():
    provider = SpotifyProvider()
    with (
        patch("app.providers.spotify.settings.SPOTIPY_CLIENT_ID", ""),
        patch("app.providers.spotify.settings.SPOTIPY_CLIENT_SECRET", ""),
    ):
        with pytest.raises(ServiceConfigurationException):
            _ = provider.spotify


def test_resolve_short_link_uses_final_redirect_url():
    mock_resp = MagicMock()
    mock_resp.url = "https://open.spotify.com/playlist/xyz789?si=123"

    with patch("app.providers.spotify.requests.head", return_value=mock_resp):
        resolved = SpotifyProvider._resolve_short_link(
            "https://spotify.link/short"
        )

    assert resolved == "https://open.spotify.com/playlist/xyz789?si=123"


def test_spotify_extract_playlist_paginates_and_matches_ytdlp():
    mock_spotify = MagicMock()
    mock_spotify.playlist.return_value = {
        "name": "Minha Playlist",
        "description": "Rock",
        "images": [{"url": "https://i.scdn.co/cover.jpg"}],
        "external_urls": {
            "spotify": "https://open.spotify.com/playlist/pl123"
        },
        "tracks": {
            "items": [
                {
                    "track": {
                        "id": "t1",
                        "type": "track",
                        "is_local": False,
                        "name": "Everlong",
                        "artists": [{"name": "Foo Fighters"}],
                        "duration_ms": 250400,
                        "album": {
                            "images": [{"url": "https://i.scdn.co/t1.jpg"}]
                        },
                        "external_urls": {
                            "spotify": "https://open.spotify.com/track/t1"
                        },
                    }
                },
                {"track": None},
                {
                    "track": {
                        "id": "local1",
                        "is_local": True,
                        "name": "Local File",
                    }
                },
            ],
            "next": "https://api.spotify.com/v1/playlists/pl123/tracks?offset=1",
        },
    }
    mock_spotify.next.return_value = {
        "items": [
            {
                "track": {
                    "id": "t2",
                    "type": "track",
                    "is_local": False,
                    "name": "Unknown Track",
                    "artists": [{"name": "Ghost"}],
                    "duration_ms": 180000,
                    "album": {"images": []},
                    "external_urls": {},
                }
            }
        ],
        "next": None,
    }

    mock_matcher = MagicMock()
    mock_matcher.match_tracks_batch.return_value = [
        MatchResult(
            matched=True,
            query="Foo Fighters - Everlong",
            video_id="yt_everlong",
            youtube_url="https://www.youtube.com/watch?v=yt_everlong",
            score=0.92,
        ),
        MatchResult(
            matched=False,
            query="Ghost - Unknown Track",
            score=0.1,
        ),
    ]

    provider = SpotifyProvider(
        spotify_client=mock_spotify,
        matcher=mock_matcher,
    )
    result = provider.extract_playlist(
        "https://open.spotify.com/intl-pt/playlist/pl123?si=abc"
    )

    assert result["name"] == "Minha Playlist"
    assert result["cover_url"] == "https://i.scdn.co/cover.jpg"
    assert result["total_tracks"] == 2
    assert result["matched_tracks"] == 1
    assert result["tracks"][0]["duration"] == 250
    assert (
        result["tracks"][0]["youtube_url"]
        == "https://www.youtube.com/watch?v=yt_everlong"
    )
    assert (
        result["tracks"][0]["source_url"]
        == "https://www.youtube.com/watch?v=yt_everlong"
    )
    assert result["tracks"][1]["matched"] is False
    assert result["tracks"][1]["youtube_url"] is None


def test_import_playlist_endpoint_accepts_json_body():
    fake_playlist = {
        "name": "Daily Mix",
        "description": "Test",
        "cover_url": "https://i.scdn.co/cover.jpg",
        "source": "spotify",
        "source_url": "https://open.spotify.com/playlist/abc",
        "total_tracks": 1,
        "matched_tracks": 1,
        "tracks": [
            {
                "id": "t1",
                "title": "Song",
                "artist": "Artist",
                "duration": 200,
                "thumbnail_url": "https://i.scdn.co/t1.jpg",
                "source": "spotify",
                "source_url": "https://www.youtube.com/watch?v=yt1",
                "original_url": "https://open.spotify.com/track/t1",
                "youtube_url": "https://www.youtube.com/watch?v=yt1",
                "video_id": "yt1",
                "matched": True,
                "match_score": 0.9,
                "search_query": "Artist - Song",
            }
        ],
    }

    fake_provider = MagicMock()
    fake_provider.validate_url.return_value = True
    fake_provider.extract_playlist.return_value = fake_playlist

    with patch(
        "app.imports.service.ProviderFactory.get_provider",
        return_value=fake_provider,
    ):
        status, _, body = asgi_request(
            "POST",
            "/api/imports/playlist",
            json_body={"url": "https://open.spotify.com/playlist/abc"},
        )

    assert status == 201
    data = json.loads(body)
    assert data["name"] == "Daily Mix"
    assert data["matched_tracks"] == 1
    assert data["tracks"][0]["youtube_url"] == "https://www.youtube.com/watch?v=yt1"
