"""`Idempotency-Key` on writes: the first reply for a key is stored and replayed for repeats, so a retry after a
dropped connection can't apply a write twice. Keys live 24 hours, per signed-in person.

The key is claimed before the write runs (status 0), so two copies arriving together can't both run: the second
gets 409 (Retry-After 5) until the first is done. A 5xx, a streamed reply or a dropped connection frees the key, so
a retry runs again. A key left claimed by a server that stopped mid-request is taken over by a retry after 5
minutes. A 429 or a 408 frees the key too, so a write turned away by a rate limit runs when it's sent again. Stored
replies are encrypted: some hold health data.

A sync push is left alone even when it carries a key (the app sends one): it's safe to repeat by itself, since each
record is written only if it's at least as new as the stored copy, so keeping its reply would cost two commits and an
encrypted copy of the whole reply on every push for nothing.
"""

from collections.abc import Awaitable, Callable
from datetime import UTC, datetime, timedelta

from fastapi import Request, Response
from fastapi.responses import JSONResponse
from sqlalchemy import delete, select, update
from sqlalchemy.dialects.postgresql import insert

from app.db import SessionLocal
from app.models import IdempotencyKey
from app.security.crypto import decrypt_bytes, encrypt_bytes
from app.security.tokens import InvalidToken, decode_access_token

WRITES = {"POST", "PUT", "PATCH", "DELETE"}
LIFETIME = timedelta(hours=24)
# A key still marked as running after this long was left by a request that never finished: a retry takes it over.
STUCK = timedelta(minutes=5)
# Writes that are safe to repeat as they are: no key is claimed or stored for them.
SAFE_TO_REPEAT = {"/v1/sync/push"}


def _error(status: int, detail: str) -> JSONResponse:
    return JSONResponse({"detail": detail}, status_code=status)


def _busy() -> JSONResponse:
    return JSONResponse(
        {"detail": "That change is still being saved. Try again in a moment."}, status_code=409, headers={"Retry-After": "5"}
    )


async def idempotency(request: Request, call_next: Callable[[Request], Awaitable[Response]]) -> Response:
    key = request.headers.get("idempotency-key")
    authorization = request.headers.get("authorization", "")
    if not key or request.method not in WRITES or not authorization.startswith("Bearer ") or request.url.path in SAFE_TO_REPEAT:
        return await call_next(request)
    if len(key) > 200:
        return _error(400, "Idempotency-Key is too long")
    try:
        user_id = decode_access_token(authorization.removeprefix("Bearer "))
    except InvalidToken:
        # The route answers 401 itself.
        return await call_next(request)
    path = request.url.path + (f"?{request.url.query}" if request.url.query else "")

    async with SessionLocal() as session:

        async def claim() -> bool:
            statement = (
                insert(IdempotencyKey)
                .values(user_id=user_id, key=key, method=request.method, path=path[:500], status=0)
                .on_conflict_do_nothing(index_elements=["user_id", "key"])
                .returning(IdempotencyKey.key)
            )
            claimed = (await session.execute(statement)).scalar_one_or_none() is not None
            await session.commit()
            return claimed

        if not await claim():
            saved = await session.scalar(select(IdempotencyKey).where(IdempotencyKey.user_id == user_id, IdempotencyKey.key == key))
            if saved is not None and datetime.now(UTC) - saved.created_at >= LIFETIME:
                # An old key used again: a new request.
                await session.execute(delete(IdempotencyKey).where(IdempotencyKey.user_id == user_id, IdempotencyKey.key == key))
                await session.commit()
                if not await claim():
                    return _busy()
            elif saved is not None:
                if saved.method != request.method or saved.path != path[:500]:
                    return _error(400, "This Idempotency-Key was used for a different request")
                if saved.status == 0:
                    # Still marked as running long after any request could be: the server stopped mid-request
                    # (a crash or a redeploy). Take the key over, in one statement so only one retry does.
                    reclaimed = await session.execute(
                        update(IdempotencyKey)
                        .where(
                            IdempotencyKey.user_id == user_id,
                            IdempotencyKey.key == key,
                            IdempotencyKey.status == 0,
                            IdempotencyKey.created_at < datetime.now(UTC) - STUCK,
                        )
                        .values(created_at=datetime.now(UTC))
                        .returning(IdempotencyKey.key)
                    )
                    taken = reclaimed.scalar_one_or_none() is not None
                    await session.commit()
                    if not taken:
                        return _busy()
                else:
                    body = decrypt_bytes(saved.body) if saved.body else b""
                    return Response(body, status_code=saved.status, media_type=saved.content_type, headers={"Idempotent-Replay": "true"})

        async def free() -> None:
            await session.execute(delete(IdempotencyKey).where(IdempotencyKey.user_id == user_id, IdempotencyKey.key == key))
            await session.commit()

        try:
            response = await call_next(request)
        except Exception:
            await free()
            raise
        content_type = response.headers.get("content-type", "")
        # A reply that only says "not now" (a server fault, too many requests, a timeout) frees the key: the same
        # write sent again later must run, not get "too many requests" back for a day.
        if response.status_code >= 500 or response.status_code in (408, 429) or "text/event-stream" in content_type:
            await free()
            return response
        body = b"".join([chunk async for chunk in response.body_iterator])  # type: ignore[attr-defined]
        saved = await session.scalar(select(IdempotencyKey).where(IdempotencyKey.user_id == user_id, IdempotencyKey.key == key))
        if saved is not None:
            saved.status = response.status_code
            saved.content_type = content_type or None
            saved.body = encrypt_bytes(body) if body else None
            await session.commit()
        headers = {k: v for k, v in response.headers.items() if k.lower() != "content-length"}
        return Response(body, status_code=response.status_code, headers=headers, media_type=None)
