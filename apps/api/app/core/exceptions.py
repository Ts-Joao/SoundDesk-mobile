from typing import Dict


class CustomException(Exception):
    def __init__(
        self,
        message: str,
        status_code: int = 400,
        code: str = "BAD_REQUEST",
        headers: Dict[str, str] | None = None,
    ):
        self.message = message
        self.status_code = status_code
        self.code = code
        self.headers = headers or {}
        super().__init__(message)


class ResourceNotFoundException(CustomException):
    def __init__(self, message: str = "Resource not found"):
        super().__init__(message=message, status_code=404, code="NOT_FOUND")


class ExternalServiceException(CustomException):
    def __init__(self, message: str = "External service error"):
        super().__init__(
            message=message,
            status_code=502,
            code="EXTERNAL_SERVICE_ERROR",
        )


class PayloadTooLargeException(CustomException):
    def __init__(self, message: str = "Request body too large"):
        super().__init__(
            message=message,
            status_code=413,
            code="PAYLOAD_TOO_LARGE",
        )


class RateLimitExceededException(CustomException):
    def __init__(
        self,
        retry_after: int,
        limit: int,
        message: str = "Muitas requisições. Tente novamente em instantes.",
    ):
        super().__init__(
            message=message,
            status_code=429,
            code="RATE_LIMIT_EXCEEDED",
            headers={
                "Retry-After": str(max(1, retry_after)),
                "X-RateLimit-Limit": str(limit),
                "X-RateLimit-Remaining": "0",
            },
        )
