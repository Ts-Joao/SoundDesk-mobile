from pathlib import Path
from typing import List

from pydantic_settings import BaseSettings, SettingsConfigDict

_API_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    ENVIRONMENT: str = "development"
    DOCS_ENABLED: bool = True
    CORS_ORIGINS: List[str] = ["http://localhost:3000"]

    MATCH_SEARCH_RESULTS: int = 5
    MATCH_MAX_WORKERS: int = 5
    MATCH_MIN_SCORE: float = 0.35

    SEARCH_MAX_RESULTS: int = 25
    IMPORT_MAX_PLAYLIST_TRACKS: int = 200

    HTTP_TIMEOUT_SECONDS: int = 10
    YTDLP_TIMEOUT_SECONDS: int = 15
    LOG_LEVEL: str = "INFO"

    # Security & abuse protection
    RATE_LIMIT_ENABLED: bool = True
    RATE_LIMIT_WINDOW_SECONDS: int = 60
    RATE_LIMIT_DEFAULT: int = 60
    RATE_LIMIT_SEARCH: int = 20
    RATE_LIMIT_IMPORTS: int = 10
    RATE_LIMIT_MATCHING: int = 20
    RATE_LIMIT_METADATA: int = 30
    TRUST_PROXY_HEADERS: bool = False
    MAX_REQUEST_BODY_BYTES: int = 16384
    MAX_URL_LENGTH: int = 2048

    model_config = SettingsConfigDict(
        env_file=(str(_API_ROOT / ".env"), ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )


settings = Settings()
