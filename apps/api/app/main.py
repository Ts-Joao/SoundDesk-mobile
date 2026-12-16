from fastapi import APIRouter, FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from starlette import status
from starlette.requests import Request
from starlette.responses import JSONResponse

from app.core.config import settings
from app.core.exceptions import CustomException
from app.core.logging import logger
from app.core.security import (
    RequestSizeLimitMiddleware,
    SecurityHeadersMiddleware,
)
from app.health.router import router as health_router
from app.imports.router import router as imports_router
from app.matching.router import router as matching_router
from app.metadata.router import router as metadata_router
from app.search.router import router as search_router

app = FastAPI(
    title="SoundDesk mobile API",
    version="1.0.0",
    docs_url="/docs" if settings.DOCS_ENABLED else None,
    redoc_url="/redoc" if settings.DOCS_ENABLED else None,
    openapi_url="/openapi.json" if settings.DOCS_ENABLED else None,
)
api_router = APIRouter(prefix="/api")

allow_all_origins = "*" in settings.CORS_ORIGINS
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.CORS_ORIGINS,
    allow_credentials=not allow_all_origins,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Content-Type", "Authorization", "Accept"],
)
app.add_middleware(RequestSizeLimitMiddleware)
app.add_middleware(SecurityHeadersMiddleware)


@app.exception_handler(CustomException)
async def custom_exception_handler(request: Request, exc: CustomException):
    return JSONResponse(
        status_code=exc.status_code,
        headers=exc.headers,
        content={
            "success": False,
            "error": {
                "code": exc.code,
                "message": exc.message,
            },
        },
    )


@app.exception_handler(RequestValidationError)
async def validation_exception_handler(
    request: Request, exc: RequestValidationError
):
    return JSONResponse(
        status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
        content={
            "success": False,
            "error": {
                "code": "VALIDATION_ERROR",
                "message": "Parâmetros ou corpo da requisição inválidos",
                "details": exc.errors(),
            },
        },
    )


@app.exception_handler(Exception)
async def global_unhandled_exception_handler(
    request: Request, exc: Exception
):
    logger.exception("Unhandled error on %s %s", request.method, request.url)
    return JSONResponse(
        status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
        content={
            "success": False,
            "error": {
                "code": "INTERNAL_SERVER_ERROR",
                "message": "Ocorreu um erro inesperado no servidor.",
            },
        },
    )


api_router.include_router(health_router)
api_router.include_router(search_router)
api_router.include_router(metadata_router)
api_router.include_router(matching_router)
api_router.include_router(imports_router)

app.include_router(api_router)
