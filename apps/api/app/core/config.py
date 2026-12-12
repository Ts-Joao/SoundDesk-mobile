from pathlib import Path
from typing import List

from pydantic_settings import BaseSettings, SettingsConfigDict

_API_ROOT = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    CORS_ORIGINS: List[str] = ["http://localhost:3000"]
    SPOTIPY_CLIENT_ID: str = ""
    SPOTIPY_CLIENT_SECRET: str = ""
    MATCH_SEARCH_RESULTS: int = 5
    MATCH_MAX_WORKERS: int = 5
    MATCH_MIN_SCORE: float = 0.35
    HTTP_TIMEOUT_SECONDS: int = 10
    LOG_LEVEL: str = "INFO"

    model_config = SettingsConfigDict(
        env_file=(str(_API_ROOT / ".env"), ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )


settings = Settings()
