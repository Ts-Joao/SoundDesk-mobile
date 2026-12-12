class CustomException(Exception):
    def __init__(
        self,
        message: str,
        status_code: int = 400,
        code: str = "BAD_REQUEST",
    ):
        self.message = message
        self.status_code = status_code
        self.code = code
        super().__init__(message)


class ResourceNotFoundException(CustomException):
    def __init__(self, message: str = "Resource not found"):
        super().__init__(message=message, status_code=404, code="NOT_FOUND")


class ServiceConfigurationException(CustomException):
    def __init__(self, message: str = "Service is not configured"):
        super().__init__(
            message=message,
            status_code=503,
            code="SERVICE_NOT_CONFIGURED",
        )


class ExternalServiceException(CustomException):
    def __init__(self, message: str = "External service error"):
        super().__init__(
            message=message,
            status_code=502,
            code="EXTERNAL_SERVICE_ERROR",
        )
