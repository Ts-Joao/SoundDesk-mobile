import json
from unittest.mock import MagicMock, patch

import pytest

from app.core.exceptions import CustomException
from app.core.security import validate_external_url
from app.providers.factory import ProviderFactory
from app.providers.spotify import SpotifyHttpClient, SpotifyProvider
from app.search.service import SearchService
from tests.conftest import asgi_request


def test_security_headers_are_attached():
    status, headers, _ = asgi_request("GET", "/api/health")
    assert status == 200
    assert headers.get("x-content-type-options") == "nosniff"
    assert headers.get("x-frame-options") == "DENY"
    assert headers.get("referrer-policy") == "no-referrer"


def test_request_size_limit_blocks_oversized_payloads():
    huge_payload = {"url": "https://open.spotify.com/playlist/" + ("a" * 20000)}

    status, _, body = asgi_request(
        "POST",
        "/api/imports/playlist",
        json_body=huge_payload,
    )
    assert status == 413
    data = json.loads(body)
    assert data["error"]["code"] == "PAYLOAD_TOO_LARGE"

    raw = json.dumps(huge_payload).encode("utf-8")
    status_stream, _, body_stream = asgi_request(
        "POST",
        "/api/imports/playlist",
        raw_body=raw,
        omit_content_length=True,
    )
    assert status_stream == 413
    assert json.loads(body_stream)["error"]["code"] == "PAYLOAD_TOO_LARGE"


def test_rate_limit_blocks_excessive_search_and_import_requests():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {"entries": []}

    with (
        patch("app.search.router.settings.RATE_LIMIT_SEARCH", 2),
        patch("app.search.service.yt_dlp.YoutubeDL", return_value=mock_ydl),
    ):
        assert asgi_request("GET", "/api/search", query="q=rock")[0] == 200
        assert asgi_request("GET", "/api/search", query="q=rock")[0] == 200
        status, headers, body = asgi_request(
            "GET", "/api/search", query="q=rock"
        )

    assert status == 429
    assert headers.get("retry-after") is not None
    assert headers.get("x-ratelimit-limit") == "2"
    assert json.loads(body)["error"]["code"] == "RATE_LIMIT_EXCEEDED"

    # Different client IP has an independent rate limit bucket.
    with (
        patch("app.search.router.settings.RATE_LIMIT_SEARCH", 1),
        patch("app.search.service.yt_dlp.YoutubeDL", return_value=mock_ydl),
    ):
        s1, _, _ = asgi_request(
            "GET", "/api/search", query="q=jazz", client=("10.0.0.1", 1000)
        )
        s2, _, _ = asgi_request(
            "GET", "/api/search", query="q=jazz", client=("10.0.0.2", 1000)
        )
    assert s1 == 200
    assert s2 == 200


@pytest.mark.parametrize(
    "bad_url",
    [
        "http://localhost:8000/playlist/123",
        "http://127.0.0.1/watch?v=123",
        "http://169.254.169.254/latest/meta-data",
        "http://192.168.1.1/playlist/123",
        "https://evil-youtube.com/watch?v=123",
        "https://youtube.com.evil.org/watch?v=123",
        "https://user:pass@open.spotify.com/playlist/123",
        "file:///etc/passwd",
        "javascript:alert(1)",
    ],
)
def test_strict_url_validation_blocks_ssrf_and_spoofed_domains(bad_url):
    valid, _ = validate_external_url(
        bad_url, allowed_domains=("youtube.com", "youtu.be", "spotify.com")
    )
    assert valid is False

    with pytest.raises(ValueError):
        ProviderFactory.get_provider(bad_url)


def test_spotify_short_link_rejects_redirect_to_non_spotify_domain():
    mock_session = MagicMock()
    mock_resp = MagicMock()
    mock_resp.url = "http://127.0.0.1/internal"
    mock_session.head.return_value = mock_resp

    client = SpotifyHttpClient(session=mock_session)
    with pytest.raises(CustomException) as exc_info:
        client.resolve_short_link("https://spotify.link/abc123")

    assert exc_info.value.status_code == 400
    assert exc_info.value.code == "UNSUPPORTED_URL"


def test_playlist_track_limit_caps_imported_tracks():
    tracks = [
        {"uri": f"spotify:track:t{i}", "title": f"Song {i}", "subtitle": "Art"}
        for i in range(10)
    ]
    payload = json.dumps(
        {
            "props": {
                "pageProps": {
                    "state": {
                        "data": {
                            "entity": {"title": "Big", "trackList": tracks}
                        }
                    }
                }
            }
        }
    )
    html = (
        '<script id="__NEXT_DATA__" '
        f'type="application/json">{payload}</script>'
    )

    mock_session = MagicMock()
    mock_session.get.return_value = MagicMock(status_code=200, text=html)
    mock_matcher = MagicMock()
    mock_matcher.match_tracks_batch.return_value = []

    provider = SpotifyProvider(
        http_client=SpotifyHttpClient(session=mock_session),
        matcher=mock_matcher,
    )
    with patch("app.providers.spotify.settings.IMPORT_MAX_PLAYLIST_TRACKS", 3):
        result = provider.extract_playlist(
            "https://open.spotify.com/playlist/4mc13TpUkoPhQ2OtOUKdBl"
        )

    assert len(mock_matcher.match_tracks_batch.call_args[0][0]) == 3
    assert result["total_tracks"] == 0


def test_search_service_enforces_max_results_cap():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {
        "entries": [
            {"id": f"v{i}", "title": f"Track {i}"} for i in range(10)
        ]
    }

    with (
        patch("app.search.service.settings.SEARCH_MAX_RESULTS", 3),
        patch("app.search.service.yt_dlp.YoutubeDL", return_value=mock_ydl),
    ):
        res = SearchService.search_youtube("test", limit=50)

    assert res.limit == 3
    assert res.total == 3
    assert len(res.results) == 3
