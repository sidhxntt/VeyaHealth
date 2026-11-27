"""Background jobs, run by the ARQ worker (`app.worker`)."""

import uuid

from arq import create_pool
from arq.connections import ArqRedis, RedisSettings

from app.config import get_settings

_pool: ArqRedis | None = None


async def pool() -> ArqRedis:
    global _pool
    if _pool is None:
        _pool = await create_pool(RedisSettings.from_dsn(get_settings().redis_url))
    return _pool


async def enqueue_document(document_id: uuid.UUID) -> None:
    await (await pool()).enqueue_job("process_document_job", str(document_id))
