"""The Veya Health API."""

import logging
import os
import re
import time
import uuid
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy.exc import DBAPIError, InterfaceError, OperationalError
from sqlalchemy.exc import TimeoutError as PoolTimeout
from starlette.routing import Match

from app import keycheck
from app.api import limits
from app.api.idempotency import idempotency
from app.api.routes import app_config, auth, care, devices, documents, health, magazine, me, ops, sync
from app.config import get_settings, production_problems
from app.observability import logs, metrics, sentry
from app.security.crypto import cipher
from app.security.tokens import InvalidToken, decode_access_token
from app.services import jobs, usage

log = logging.getLogger("veyahealth")

_REQUEST_ID = re.compile(r"^[\w-]{8,64}$")


def _check_production() -> None:
    settings = get_settings()
    if settings.env != "production":
        return
    problems = production_problems(settings)
    if problems:
        raise RuntimeError("Not starting in production:\n- " + "\n- ".join(problems))
    # Behind a proxy, uvicorn (--proxy-headers) takes the caller's address from X-Forwarded-For only when the proxy
    # is in FORWARDED_ALLOW_IPS. Unset, every request looks like it comes from the proxy, so the per-IP sign-in
    # limit is shared by everyone; "*" believes an address the caller wrote. See README › Production.
    forwarded = os.environ.get("FORWARDED_ALLOW_IPS", "").strip()
    if not forwarded or forwarded == "*":
        log.warning("FORWARDED_ALLOW_IPS is %s: set it to the proxy's addresses so per-IP limits see real callers", forwarded or "unset")


def _route(request: Request) -> str:
    """The route's pattern (`/v1/documents/{document_id}`), never the real ids."""
    route = request.scope.get("route")
    if route is not None:
        return getattr(route, "path", "unmatched")
    for candidate in request.app.router.routes:
        match, _ = candidate.matches(request.scope)
        if match == Match.FULL:
            return getattr(candidate, "path", "unmatched")
    return "unmatched"


def _user_id(request: Request) -> str | None:
    authorization = request.headers.get("authorization", "")
    if not authorization.startswith("Bearer "):
        return None
    try:
        return str(decode_access_token(authorization.removeprefix("Bearer ")))
    except InvalidToken:
        return None


def _database_down(error: Exception) -> bool:
    """The database can't be reached (down, restarting, out of connections), as opposed to a bug."""
    if isinstance(error, OperationalError | InterfaceError | PoolTimeout | ConnectionError):
        return True
    return isinstance(error, DBAPIError) and error.connection_invalidated


_UNAVAILABLE = {
    "database": "Veya Health can't reach its database right now. Your changes are kept on this phone; try again in a minute.",
    "queue": "That couldn't be started just now. Try again in a minute.",
}


def _unavailable(cause: str) -> JSONResponse:
    metrics.unavailable.labels(cause=cause).inc()
    return JSONResponse({"detail": _UNAVAILABLE[cause]}, status_code=503, headers={"Retry-After": "30"})


@asynccontextmanager
async def _lifespan(app: FastAPI) -> AsyncIterator[None]:
    # Logs whether ENCRYPTION_KEYS reads what's stored; in production, refuses to start when it reads none of it.
    await keycheck.startup_check()
    yield


def create_app() -> FastAPI:
    settings = get_settings()
    logs.setup("api")
    _check_production()
    cipher()  # Fail fast on bad encryption keys.
    sentry.init("api")

    app = FastAPI(
        title="Veya Health API",
        version="0.1.0",
        summary="Accounts, sync, document reading and Care+ for the Veya Health app.",
        docs_url="/docs" if settings.is_dev else None,
        redoc_url=None,
        openapi_url="/openapi.json" if settings.is_dev else None,
        lifespan=_lifespan,
    )

    @app.exception_handler(jobs.QueueUnavailable)
    async def queue_unavailable(request: Request, error: jobs.QueueUnavailable) -> JSONResponse:
        # Logged where it happened (services/jobs.py).
        return _unavailable("queue")

    # Innermost first. Oversized bodies are refused before they're read; it sits next to the routes so the 413 it
    # raises mid-read reaches FastAPI as itself (an outer BaseHTTPMiddleware would wrap it in an exception group).
    app.add_middleware(limits.BodyLimit)
    # A repeated write is answered before anything else runs.
    app.middleware("http")(idempotency)
    # gzip for JSON (sync pulls are large); never for Care+'s stream, which Starlette leaves alone.
    app.add_middleware(GZipMiddleware, minimum_size=1000)
    if settings.cors_origins:
        app.add_middleware(CORSMiddleware, allow_origins=settings.cors_origins, allow_methods=["*"], allow_headers=["*"])

    @app.middleware("http")
    async def observe(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
        """Every reply carries an X-Request-Id (the caller's, or a new one), and every log line while answering it
        does too, so a report can be matched to its log lines. Times every request for /metrics. Method, route,
        status and time only: never bodies, which hold health data."""
        given = request.headers.get("x-request-id")
        request_id = given if given and _REQUEST_ID.match(given) else uuid.uuid4().hex
        token = logs.request_id.set(request_id)
        # "Today" for Care+'s daily cap is the person's own day: the app sends its IANA time zone (India otherwise).
        zone = usage.use_zone(request.headers.get("x-time-zone"))
        started = time.perf_counter()
        try:
            try:
                response = await call_next(request)
            except Exception as error:
                if _database_down(error):
                    # Not a bug: logged without a trace, not sent to Sentry (/health/ready and its alert cover it),
                    # and answered 503 so the app says so and tries again.
                    log.error("database unavailable: %s", type(error).__name__)
                    response = _unavailable("database")
                else:
                    # Unexpected: logged, reported to Sentry with its tags, and answered as a plain 500.
                    log.exception("unhandled error")
                    sentry.report(
                        error, request_id=request_id, route=_route(request), method=request.method, user_id=_user_id(request) or ""
                    )
                    response = JSONResponse({"detail": "Something went wrong on our side. Try again soon."}, status_code=500)
            elapsed = time.perf_counter() - started
            route = _route(request)
            labels = {"method": request.method, "route": route, "status": str(response.status_code)}
            metrics.http_requests.labels(**labels).inc()
            metrics.http_duration.labels(**labels).observe(elapsed)
            response.headers["x-request-id"] = request_id
            if request.url.path not in ("/health", "/metrics"):
                log.info(
                    "%s %s %s %.0fms",
                    request.method,
                    route,
                    response.status_code,
                    elapsed * 1000,
                    extra={"method": request.method, "route": route, "status": response.status_code, "ms": round(elapsed * 1000)},
                )
            return response
        finally:
            usage.reset_zone(zone)
            logs.request_id.reset(token)

    for router in (
        health.router,
        auth.router,
        me.router,
        care.router,
        devices.router,
        app_config.router,
        magazine.router,
        ops.router,
        ops.admin,
    ):
        app.include_router(router)
    # Flood limits per person, on the routers so the routes stay as they are (app/api/limits.py).
    app.include_router(sync.router, dependencies=[Depends(limits.sync_limit)])
    app.include_router(documents.router, dependencies=[Depends(limits.documents_limit)])
    return app


app = create_app()
