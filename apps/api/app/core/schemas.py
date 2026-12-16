from urllib.parse import urlparse

from pydantic import BaseModel, Field

from app.core.config import settings
from app.core.exceptions import CustomException


class UrlPayload(BaseModel):
    url: str | None = Field(
        default=None,
        max_length=2048,
        json_schema_extra={"example": ""},
    )


def normalize_url(url: str) -> str:
    """Trim URL and add https:// scheme if missing for domain URLs."""
    cleaned = (url or "").strip()
    if not cleaned:
        return ""
    if any(ord(ch) < 32 or ord(ch) == 127 for ch in cleaned):
        raise CustomException(
            message="URL contém caracteres inválidos.",
            status_code=422,
            code="VALIDATION_ERROR",
        )
    if len(cleaned) > settings.MAX_URL_LENGTH:
        raise CustomException(
            message=(
                f"URL excede o limite de {settings.MAX_URL_LENGTH} caracteres."
            ),
            status_code=422,
            code="VALIDATION_ERROR",
        )
    parsed = urlparse(cleaned)
    if not parsed.scheme and not cleaned.startswith("spotify:"):
        first_segment = cleaned.split("/", 1)[0]
        if "." in first_segment:
            return f"https://{cleaned}"
    return cleaned


def resolve_request_url(
    payload: UrlPayload | None,
    url: str | None,
) -> str:
    """Resolve URL from JSON body or query parameter."""
    body_url = (payload.url or "").strip() if payload else ""
    # Swagger UI pre-fills string fields with "string" when left untouched.
    if body_url.lower() == "string":
        body_url = ""

    query_url = (url or "").strip()
    resolved = body_url or query_url
    if not resolved:
        raise CustomException(
            message=(
                "Informe uma URL válida no corpo da requisição "
                "ou no parâmetro 'url'."
            ),
            status_code=422,
            code="VALIDATION_ERROR",
        )
    if len(resolved) > settings.MAX_URL_LENGTH:
        raise CustomException(
            message=(
                f"URL excede o limite de {settings.MAX_URL_LENGTH} caracteres."
            ),
            status_code=422,
            code="VALIDATION_ERROR",
        )
    return resolved
