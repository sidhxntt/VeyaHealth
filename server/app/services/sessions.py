"""Signed-in requests without the database. Every request with an access token checks that the person still exists
and that its sign-in (refresh-token family) hasn't been revoked: two database reads. The answer is kept in Redis for
`SESSION_CACHE_SECONDS` (a minute), as Veya Money does, so most requests read one Redis key pair instead.

- `auth:family:<id>` says a sign-in is live; signing out and revoking delete it.
- `auth:user:<id>` holds the person's row; changing their name or email, merging their account away and deleting it
  delete it. Either key missing means the full check runs again.

So a revoked sign-in stops working at once; only a request already halfway through its check when the sign-in ends
can keep it alive, for at most the cache time. If Redis can't be reached, every request checks the database (and
Redis isn't tried again for a few seconds).
"""

import json
import logging
import time
import uuid
from collections.abc import Sequence
from datetime import datetime
from typing import Any

from redis.exceptions import RedisError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import make_transient_to_detached

from app.config import get_settings
from app.models import User
from app.services.ratelimit import redis

log = logging.getLogger(__name__)

_COLUMNS = [column.key for column in User.__table__.columns]
_DATES = {"created_at", "updated_at", "last_seen_at"}
_skip_until = 0.0


def _family_key(family_id: uuid.UUID) -> str:
    return f"auth:family:{family_id}"


def _user_key(user_id: uuid.UUID) -> str:
    return f"auth:user:{user_id}"


def _usable() -> bool:
    return get_settings().session_cache_seconds > 0 and time.monotonic() >= _skip_until


def _failed() -> None:
    global _skip_until
    _skip_until = time.monotonic() + 5.0
    log.warning("Redis can't be reached: signed-in requests check the database", exc_info=True)


def _snapshot(user: User) -> str:
    row: dict[str, Any] = {}
    for key in _COLUMNS:
        value = getattr(user, key)
        row[key] = value.isoformat() if isinstance(value, datetime) else str(value) if isinstance(value, uuid.UUID) else value
    return json.dumps(row)


def _restore(session: AsyncSession, raw: bytes | str) -> User:
    """The cached row as a `User` in this session, as if just read from the database (no query; every column set, so
    nothing loads later). Changes to it are saved like any loaded row's."""
    row = json.loads(raw)
    values = {key: (datetime.fromisoformat(row[key]) if key in _DATES and row[key] else row[key]) for key in _COLUMNS}
    values["id"] = uuid.UUID(values["id"])
    user = User(**values)
    make_transient_to_detached(user)
    session.add(user)
    return user


async def cached(session: AsyncSession, user_id: uuid.UUID, family_id: uuid.UUID) -> User | None:
    """The signed-in person, when both this sign-in and their row are in the cache."""
    if not _usable():
        return None
    try:
        live, row = await redis().mget([_family_key(family_id), _user_key(user_id)])
    except (RedisError, OSError):
        _failed()
        return None
    if not live or not row:
        return None
    return _restore(session, row)


async def remember(user: User, family_id: uuid.UUID) -> None:
    """After the database said this sign-in is live."""
    if not _usable():
        return
    ttl = get_settings().session_cache_seconds
    try:
        async with redis().pipeline(transaction=False) as pipe:
            pipe.set(_family_key(family_id), b"1", ex=ttl)
            pipe.set(_user_key(user.id), _snapshot(user), ex=ttl)
            await pipe.execute()
    except (RedisError, OSError):
        _failed()


async def forget(*, families: Sequence[uuid.UUID] = (), users: Sequence[uuid.UUID] = ()) -> None:
    """Ends cached sign-ins (signed out, revoked) and cached rows (renamed, merged away, deleted). Call after the
    change is committed. A failure is logged; the keys run out within the cache time anyway."""
    keys = [_family_key(family) for family in families] + [_user_key(user) for user in users]
    if not keys or get_settings().session_cache_seconds <= 0:
        return
    try:
        await redis().delete(*keys)
    except (RedisError, OSError):
        log.warning("could not clear %d cached sign-in keys", len(keys), exc_info=True)
