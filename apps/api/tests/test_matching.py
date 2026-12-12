import json
from unittest.mock import MagicMock, patch

from app.matching.service import YoutubeMatchingService, normalize_text
from tests.conftest import asgi_request


def test_normalize_text_removes_accents_and_noise():
    raw = "Açaí (Official Music Video) [HD] feat. João"
    assert normalize_text(raw) == "acai"


def test_score_candidate_prefers_official_studio_over_live_remix():
    studio = {
        "id": "vid_studio",
        "title": "Bohemian Rhapsody",
        "channel": "Queen - Topic",
        "duration": 354,
    }
    live = {
        "id": "vid_live",
        "title": "Queen - Bohemian Rhapsody (Live Aid 1985)",
        "channel": "Random Fan",
        "duration": 420,
    }

    studio_score = YoutubeMatchingService.score_candidate(
        target_title="Bohemian Rhapsody",
        target_artist="Queen",
        target_duration=355,
        candidate=studio,
    )
    live_score = YoutubeMatchingService.score_candidate(
        target_title="Bohemian Rhapsody",
        target_artist="Queen",
        target_duration=355,
        candidate=live,
    )

    assert studio_score > live_score
    assert studio_score >= 0.8


def test_match_track_picks_best_ytdlp_candidate():
    fake_entries = [
        {
            "id": "wrong1",
            "title": "Numb (Slowed + Reverb)",
            "channel": "LoFi Edits",
            "duration": 240,
        },
        {
            "id": "best1",
            "title": "Numb (Official Audio)",
            "channel": "Linkin Park",
            "duration": 186,
            "thumbnail": "https://img.youtube.com/best1.jpg",
        },
    ]

    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {"entries": fake_entries}

    with patch("app.matching.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        service = YoutubeMatchingService(max_results=5, min_score=0.35)
        result = service.match_track(
            title="Numb",
            artist="Linkin Park",
            duration=185,
        )

    assert result.matched is True
    assert result.video_id == "best1"
    assert result.youtube_url == "https://www.youtube.com/watch?v=best1"
    assert result.query == "Linkin Park - Numb"
    assert len(result.candidates) == 2


def test_match_tracks_batch_preserves_order_and_handles_errors():
    def fake_extract(query: str, download: bool = False):
        if "Fail" in query:
            raise RuntimeError("yt-dlp timeout")
        return {
            "entries": [
                {
                    "id": "ok_vid",
                    "title": "Yellow",
                    "channel": "Coldplay - Topic",
                    "duration": 267,
                }
            ]
        }

    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.side_effect = fake_extract

    tracks = [
        {"title": "Yellow", "artist": "Coldplay", "duration": 267},
        {"title": "Fail Song", "artist": "Nobody", "duration": 200},
    ]

    with patch("app.matching.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        service = YoutubeMatchingService(max_workers=2)
        results = service.match_tracks_batch(tracks)

    assert len(results) == 2
    assert results[0].matched is True
    assert results[0].video_id == "ok_vid"
    assert results[1].matched is False
    assert "yt-dlp timeout" in (results[1].error or "")


def test_matching_endpoint():
    mock_ydl = MagicMock()
    mock_ydl.__enter__.return_value = mock_ydl
    mock_ydl.extract_info.return_value = {
        "entries": [
            {
                "id": "abc123",
                "title": "Time",
                "channel": "Pink Floyd - Topic",
                "duration": 413,
            }
        ]
    }

    with patch("app.matching.service.yt_dlp.YoutubeDL", return_value=mock_ydl):
        status, _, body = asgi_request(
            "POST",
            "/api/matching",
            json_body={
                "title": "Time",
                "artist": "Pink Floyd",
                "duration": 413,
            },
        )

    assert status == 200
    data = json.loads(body)
    assert data["matched"] is True
    assert data["video_id"] == "abc123"
    assert data["youtube_url"] == "https://www.youtube.com/watch?v=abc123"
