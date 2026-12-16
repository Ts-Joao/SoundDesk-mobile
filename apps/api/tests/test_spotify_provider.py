import json
from unittest.mock import MagicMock, patch

import pytest

from app.core.exceptions import (
    ExternalServiceException,
    ResourceNotFoundException,
)
from app.matching.schemas import MatchResult
from app.providers.factory import ProviderFactory
from app.providers.spotify import SpotifyHttpClient, SpotifyProvider
from tests.conftest import asgi_request


def _make_embed_html(entity: dict) -> str:
    payload = json.dumps(
        {"props": {"pageProps": {"state": {"data": {"entity": entity}}}}}
    )
    return (
        '<html><body><script id="__NEXT_DATA__" '
        f'type="application/json">{payload}</script></body></html>'
    )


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
    assert isinstance(
        ProviderFactory.get_provider(
            "open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M"
        ),
        SpotifyProvider,
    )
    with pytest.raises(ValueError):
        ProviderFactory.get_provider("https://example.com/music")


def test_resolve_short_link_uses_final_redirect_url():
    mock_session = MagicMock()
    mock_resp = MagicMock()
    mock_resp.url = "https://open.spotify.com/playlist/xyz789?si=123"
    mock_session.head.return_value = mock_resp

    client = SpotifyHttpClient(session=mock_session)
    resolved = client.resolve_short_link("https://spotify.link/short")

    assert resolved == "https://open.spotify.com/playlist/xyz789?si=123"


def test_spotify_http_client_maps_404_and_non_200():
    mock_session = MagicMock()
    resp_404 = MagicMock(status_code=404)
    mock_session.get.return_value = resp_404

    client = SpotifyHttpClient(session=mock_session)
    with pytest.raises(ResourceNotFoundException):
        client.fetch_embed_html("playlist", "missing123")

    resp_500 = MagicMock(status_code=500)
    mock_session.get.return_value = resp_500
    with pytest.raises(ExternalServiceException):
        client.fetch_embed_html("playlist", "broken123")


def test_spotify_extract_playlist_from_embed_and_matches_ytdlp():
    embed_html = _make_embed_html(
        {
            "name": "Funk",
            "title": "Funk",
            "description": "Minha playlist",
            "coverArt": {
                "sources": [{"url": "https://mosaic.scdn.co/640/cover"}]
            },
            "trackList": [
                {
                    "uri": "spotify:track:t1",
                    "title": "Everlong",
                    "subtitle": "Foo Fighters,\xa0Dave Grohl",
                    "duration": 250400,
                },
                {
                    "uri": "spotify:track:t2",
                    "title": "Unknown Track",
                    "subtitle": "Ghost",
                    "duration": 180000,
                },
            ],
        }
    )

    mock_session = MagicMock()
    mock_session.get.return_value = MagicMock(status_code=200, text=embed_html)
    client = SpotifyHttpClient(session=mock_session)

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

    provider = SpotifyProvider(http_client=client, matcher=mock_matcher)
    result = provider.extract_playlist(
        "https://open.spotify.com/intl-pt/playlist/4mc13TpUkoPhQ2OtOUKdBl?si=abc"
    )

    assert result["name"] == "Funk"
    assert result["cover_url"] == "https://mosaic.scdn.co/640/cover"
    assert result["total_tracks"] == 2
    assert result["matched_tracks"] == 1
    assert result["tracks"][0]["artist"] == "Foo Fighters, Dave Grohl"
    assert result["tracks"][0]["duration"] == 250
    assert (
        result["tracks"][0]["youtube_url"]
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
    assert (
        data["tracks"][0]["youtube_url"]
        == "https://www.youtube.com/watch?v=yt1"
    )


def test_import_playlist_uses_query_when_body_has_swagger_placeholder():
    fake_playlist = {
        "name": "Funk",
        "description": "",
        "cover_url": None,
        "source": "spotify",
        "source_url": "https://open.spotify.com/playlist/4mc13TpUkoPhQ2OtOUKdBl",
        "total_tracks": 0,
        "matched_tracks": 0,
        "tracks": [],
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
            query="url=https%3A%2F%2Fopen.spotify.com%2Fplaylist%2F4mc13TpUkoPhQ2OtOUKdBl",
            json_body={"url": "string"},
        )

    assert status == 201
    data = json.loads(body)
    assert data["name"] == "Funk"
    fake_provider.extract_playlist.assert_called_once_with(
        "https://open.spotify.com/playlist/4mc13TpUkoPhQ2OtOUKdBl"
    )


def test_import_playlist_rejects_placeholder_only_with_422():
    status, _, body = asgi_request(
        "POST",
        "/api/imports/playlist",
        json_body={"url": "string"},
    )
    assert status == 422
    data = json.loads(body)
    assert data["error"]["code"] == "VALIDATION_ERROR"
