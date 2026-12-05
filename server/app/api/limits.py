"""Flood limits: how often one person may sync and upload, and how large a request body may be.

The per-person limits are router dependencies (`app.main` puts them on the sync and documents routers). They read
the person from the access token without a database call; a request without a valid token passes through and the
route answers 401 itself. Past a limit: 429 with Retry-After.

The body cap is ASGI middleware, so an oversized request is refused before it's read: at once when Content-Length
says so, and as soon as the bytes read pass the cap when it doesn't (413 either way).
"""

import time

from fastapi import HTTPException, Request, status
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import get_settings
from app.observability import metrics
from app.security.tokens import InvalidToken, decode_access_token
from app.services import ratelimit

MB = 1024 * 1024
# Care+'s meal photo is up to 8,000,000 characters of base64 (schemas/care.py), plus the JSON around it.
MEAL_BODY = 9 * MB
# A multipart form's boundaries and fields around the file.
FORM_OVERHEAD = MB


def _person(request: Request) -> str | None:
    authorization = request.headers.get("authorization", "")
    if not authorization.startswith("Bearer "):
        return None
    try:
        return str(decode_access_token(authorization.removeprefix("Bearer ")))
    except InvalidToken:
        return None


def _refuse(limit: str, retry_after: int, detail: str) -> HTTPException:
    metrics.limited.labels(limit=limit).inc()
    return HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, detail, headers={"Retry-After": str(retry_after)})


def _to_next_minute() -> int:
    return 60 - int(time.time() % 60) or 1


async def sync_limit(request: Request) -> None:
    """Pushes and pulls per person per minute (SYNC_PUSHES_PER_MINUTE, SYNC_PULLS_PER_MINUTE)."""
    person = _person(request)
    if person is None:
        return
    settings = get_settings()
    if request.method == "POST":
        name, per_minute = "sync-push", settings.sync_pushes_per_minute
    else:
        name, per_minute = "sync-pull", settings.sync_pulls_per_minute
    if not await ratelimit.allow_window(f"{name}:{person}", per_minute, 60):
        raise _refuse(name, _to_next_minute(), "Syncing a lot right now. It will carry on in a minute.")


async def documents_limit(request: Request) -> None:
    """Uploads and retries (each starts a reading) per person per minute and per day; everything else on documents
    (polling, files, deletes) per minute, more widely."""
    person = _person(request)
    if person is None:
        return
    settings = get_settings()
    if request.method == "POST":
        if not await ratelimit.allow_window(f"uploads:{person}", settings.uploads_per_minute, 60):
            raise _refuse("uploads", _to_next_minute(), "Too many uploads at once. Try again in a minute.")
        if not await ratelimit.allow_window(f"uploads-day:{person}", settings.uploads_per_day, 86400):
            raise _refuse("uploads-day", 86400 - int(time.time() % 86400), "That's the most documents for one day. Try again tomorrow.")
    elif not await ratelimit.allow_window(f"documents-read:{person}", settings.document_reads_per_minute, 60):
        raise _refuse("documents-read", _to_next_minute(), "Too many requests at once. Try again in a minute.")


def body_cap(method: str, path: str) -> int | None:
    """The largest body this request may send, in bytes (None: no body expected, nothing to cap)."""
    if method not in ("POST", "PUT", "PATCH", "DELETE"):
        return None
    settings = get_settings()
    if method == "POST" and path.rstrip("/") == "/v1/documents":
        return settings.max_upload_mb * MB + FORM_OVERHEAD
    if path == "/v1/sync/push":
        return settings.max_sync_push_mb * MB
    if path == "/v1/care/meal":
        return MEAL_BODY
    return settings.max_body_mb * MB


class TooLarge(HTTPException):
    """Raised while the body is read, so FastAPI answers it as the 413 it is."""

    def __init__(self) -> None:
        super().__init__(status.HTTP_413_CONTENT_TOO_LARGE, "That's too large to send in one go.")


class BodyLimit:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        cap = body_cap(scope["method"], scope["path"])
        if cap is None:
            await self.app(scope, receive, send)
            return
        length = next((value for name, value in scope["headers"] if name == b"content-length"), None)
        if length is not None:
            try:
                declared = int(length)
            except ValueError:
                declared = -1
            if declared < 0 or declared > cap:
                await self._refuse(send, declared < 0)
                return

        seen = 0

        async def counted() -> Message:
            nonlocal seen
            message = await receive()
            if message["type"] == "http.request":
                seen += len(message.get("body", b""))
                if seen > cap:
                    metrics.too_large.inc()
                    raise TooLarge
            return message

        await self.app(scope, counted, send)

    @staticmethod
    async def _refuse(send: Send, malformed: bool) -> None:
        if malformed:
            code, body = 400, b'{"detail":"Content-Length isn\'t a number."}'
        else:
            metrics.too_large.inc()
            code, body = 413, b'{"detail":"That\'s too large to send in one go."}'
        await send(
            {
                "type": "http.response.start",
                "status": code,
                "headers": [
                    (b"content-type", b"application/json"),
                    (b"content-length", str(len(body)).encode()),
                    (b"connection", b"close"),
                ],
            }
        )
        await send({"type": "http.response.body", "body": body})
