from pydantic import BaseModel, Field

from app.core.exceptions import CustomException


class UrlPayload(BaseModel):
    url: str = Field(..., min_length=1)


def resolve_request_url(
    payload: UrlPayload | None,
    url: str | None,
) -> str:
    """Resolve URL from JSON body or query parameter."""
    resolved = (payload.url if payload else None) or url
    if not resolved or not resolved.strip():
        raise CustomException(
            message="Informe o parâmetro 'url' no corpo ou na query string.",
            status_code=422,
            code="VALIDATION_ERROR",
        )
    return resolved.strip()
