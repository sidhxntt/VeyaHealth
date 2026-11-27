"""The VeyaWell API."""

import logging
import time
import uuid
from collections.abc import Awaitable, Callable

from fastapi import FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware

from app.api.routes import auth, care, documents, health, me, sync
from app.config import get_settings
from app.security.crypto import cipher

log = logging.getLogger("veyawell")


def _check_production() -> None:
    settings = get_settings()
    if settings.env != "production":
        return
    if settings.jwt_secret.startswith("dev-only"):
        raise RuntimeError("Set JWT_SECRET in production")
    if not settings.encryption_keys:
        raise RuntimeError("Set ENCRYPTION_KEYS in production")


def create_app() -> FastAPI:
    settings = get_settings()
    logging.basicConfig(level=settings.log_level, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    _check_production()
    cipher()  # Fail fast on bad encryption keys.

    app = FastAPI(
        title="VeyaWell API",
        version="0.1.0",
        summary="Accounts, sync, document reading and Care+ for the VeyaWell app.",
        docs_url="/docs" if settings.is_dev else None,
        redoc_url=None,
        openapi_url="/openapi.json" if settings.is_dev else None,
    )
    if settings.cors_origins:
        app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["*"], allow_headers=["*"])

    @app.middleware("http")
    async def request_log(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
        # Method, path, status and time only: never bodies, which hold health data.
        request_id = request.headers.get("x-request-id") or uuid.uuid4().hex[:16]
        started = time.perf_counter()
        response = await call_next(request)
        response.headers["x-request-id"] = request_id
        log.info(
            "%s %s %s %.0fms id=%s",
            request.method,
            request.url.path,
            response.status_code,
            (time.perf_counter() - started) * 1000,
            request_id,
        )
        return response

    for router in (health.router, auth.router, me.router, sync.router, documents.router, care.router):
        app.include_router(router)
    return app


app = create_app()
