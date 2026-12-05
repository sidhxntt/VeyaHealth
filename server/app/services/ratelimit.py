"""Per-person and per-IP limits, counted in Redis in fixed windows.

If Redis can't be reached the limits still hold: each process counts on its own until Redis is back (so with
several API processes a person gets a few times the limit, never an open door). A failed Redis call is not tried
again for a few seconds, so an outage doesn't add a timeout to every request. Each fallback is logged, at most once
a minute.
"""

import logging
import time
import uuid

from redis.asyncio import Redis
from redis.exceptions import RedisError

from app.config import get_settings
from app.observability import metrics

log = logging.getLogger(__name__)

_redis: Redis | None = None
# After a failed call, Redis is skipped until this moment (time.monotonic()).
_skip_until = 0.0
_RETRY_AFTER_FAILURE = 5.0
_last_warning = 0.0
# The fallback counts: bucket → (count, when the window ends). Pruned when it grows.
_local: dict[str, tuple[int, float]] = {}
_LOCAL_MAX = 20_000


def redis() -> Redis:
    global _redis
    if _redis is None:
        _redis = Redis.from_url(get_settings().redis_url, socket_timeout=1, socket_connect_timeout=1)
    return _redis


def _count_here(bucket: str, ttl: int) -> int:
    now = time.monotonic()
    if len(_local) > _LOCAL_MAX:
        for key in [key for key, (_, ends) in _local.items() if ends <= now]:
            del _local[key]
        if len(_local) > _LOCAL_MAX:
            _local.clear()
    count, ends = _local.get(bucket, (0, now + ttl))
    if ends <= now:
        count, ends = 0, now + ttl
    _local[bucket] = (count + 1, ends)
    return count + 1


def _redis_failed() -> None:
    global _skip_until, _last_warning
    now = time.monotonic()
    _skip_until = now + _RETRY_AFTER_FAILURE
    metrics.ratelimit_fallbacks.inc()
    if now - _last_warning > 60:
        _last_warning = now
        log.warning("Redis can't be reached: rate limits are counted in this process until it's back")


async def _count(bucket: str, ttl: int) -> int:
    """Adds one to `bucket` (which names its window) and returns the count so far."""
    if time.monotonic() >= _skip_until:
        try:
            count = int(await redis().incr(bucket))
            if count == 1:
                await redis().expire(bucket, ttl)
            return count
        except (RedisError, OSError):
            _redis_failed()
    return _count_here(bucket, ttl)


async def allow(user_id: uuid.UUID, bucket: str, per_minute: int) -> bool:
    """At most `per_minute` of `bucket` (care, sync-push, …) for this person in each minute."""
    return await _count(f"rate:{bucket}:{user_id}:{int(time.time() // 60)}", 70) <= per_minute


async def allow_window(key: str, limit: int, window_seconds: int) -> bool:
    """At most `limit` in each fixed window of `window_seconds`, for any key (an IP, a user and what they do)."""
    return await _count(f"rate:{key}:{int(time.time() // window_seconds)}", window_seconds + 10) <= limit


def reset_fallback() -> None:
    """Forgets the in-process counts and tries Redis again at once (the tests)."""
    global _skip_until
    _local.clear()
    _skip_until = 0.0
