import json
from unittest.mock import MagicMock, patch

from app.matching.schemas import MatchResult
from app.providers.spotify import SpotifyHttpClient, SpotifyProvider
from app.providers.youtube import YoutubeProvider
from tests.conftest import asgi_request


def test_spotify_extract_track_from_embed_and_import_track_endpoint():
    payload = json.dumps(
        {
            "props": {
                "pageProps": {
                    "state": {
                        "data": {
                            "entity": {
                                "title": "Starlight",
                                "artists": [{"name": "Muse"}],
                                "duration": 239800,
                                "visualIdentity": {
                                    "image": [
                                        {
                                            "url": "https://i.scdn.co/300.jpg",
                                            "maxWidth": 300,
                                        },
                                        {
                                            "url": "https://i.scdn.co/640.jpg",
                                            "maxWidth": 640,
                                        },
                                    ]
                                },
                            }
                        }
                    }
                }
            }
        }
    )
    embed_html = (
        '<html><script id="__NEXT_DATA__" '
        f'type="application/json">{payload}</script></html>'
    )

    mock_session = MagicMock()
    mock_session.get.return_value = MagicMock(status_code=200, text=embed_html)
    client = SpotifyHttpClient(session=mock_session)

    mock_matcher = MagicMock()
    mock_matcher.match_track.return_value = MatchResult(
        matched=True,
        query="Muse - Starlight",
        video_id="yt_starlight",
        youtube_url="https://www.youtube.com/watch?v=yt_starlight",
        score=0.95,
    )

    provider = SpotifyProvider(http_client=client, matcher=mock_matcher)
    with patch(
        "app.imports.service.ProviderFactory.get_provider",
        return_value=provider,
    ):
        status, _, body = asgi_request(
            "POST",
            "/api/imports/track",
            query="url=https://open.spotify.com/track/642CYUP67bAhEmbu0wEx3C",
        )

    assert status == 201
    data = json.loads(body)
    assert data["title"] == "Starlight"
    assert data["artist"] == "Muse"
    assert data["duration"] == 240
    assert data["thumbnail_url"] == "https://i.scdn.co/640.jpg"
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
