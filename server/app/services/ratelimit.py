"""A simple per-user, per-minute limit kept in Redis. If Redis is down the
request is allowed: Care+ shouldn't fail because of the limiter."""

import time
import uuid

from redis.asyncio import Redis
from redis.exceptions import RedisError

from app.config import get_settings

_redis: Redis | None = None


def redis() -> Redis:
    global _redis
    if _redis is None:
        _redis = Redis.from_url(get_settings().redis_url, socket_timeout=1, socket_connect_timeout=1)
    return _redis


async def allow(user_id: uuid.UUID, bucket: str, per_minute: int) -> bool:
    key = f"rate:{bucket}:{user_id}:{int(time.time() // 60)}"
    try:
        count = await redis().incr(key)
        if count == 1:
            await redis().expire(key, 70)
    except RedisError:
        return True
    return count <= per_minute
