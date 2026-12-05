"""Background jobs, run by the ARQ worker (`app.worker`).

When Redis can't be reached, queueing raises `QueueUnavailable` (logged here), which the API answers as a 503 with
a plain message (`app.main`), never a 500. The pool waits about a second for Redis, not the five arq would.

Reading documents has its own queue (`DOCUMENTS_QUEUE`), worked at one document per CPU: text recognition is slow
and CPU-bound, so a burst of scans waits its turn there and never holds up a push or the nightly cleanup.
"""

import dataclasses
import logging
import uuid
from typing import Any

from arq import create_pool
from arq.connections import ArqRedis, RedisSettings
from arq.constants import default_queue_name
from redis.exceptions import RedisError

from app.config import get_settings
from app.services.push import Push

log = logging.getLogger(__name__)

_pool: ArqRedis | None = None

DOCUMENTS_QUEUE = "arq:documents"
# Every other job goes on arq's default queue.
_QUEUES = {"process_document_job": DOCUMENTS_QUEUE}
# Each queue by the name metrics and /admin show.
QUEUES = {"default": default_queue_name, "documents": DOCUMENTS_QUEUE}


def queue_for(function: str) -> str:
    """The queue a job runs from."""
    return _QUEUES.get(function, default_queue_name)


class QueueUnavailable(Exception):
    """The job queue (Redis) couldn't be reached, so the job wasn't queued."""


def redis_settings() -> RedisSettings:
    settings = RedisSettings.from_dsn(get_settings().redis_url)
    settings.conn_timeout = 1
    settings.conn_retries = 1
    settings.conn_retry_delay = 0
    return settings


async def pool() -> ArqRedis:
    global _pool
    if _pool is None:
        try:
            _pool = await create_pool(redis_settings())
        except (RedisError, OSError) as error:
            log.error("job queue unavailable: Redis can't be reached (%s)", type(error).__name__)
            raise QueueUnavailable from error
    return _pool


async def _enqueue(function: str, *args: object, **options: Any) -> None:
    try:
        await (await pool()).enqueue_job(function, *args, _queue_name=queue_for(function), **options)
    except QueueUnavailable:
        raise
    except (RedisError, OSError) as error:
        log.error("couldn't queue %s: Redis can't be reached (%s)", function, type(error).__name__)
        raise QueueUnavailable from error


async def enqueue_document(document_id: uuid.UUID, defer_by: int | None = None) -> None:
    """Queues reading a document, after `defer_by` seconds when given (waiting for its other pages)."""
    await _enqueue("process_document_job", str(document_id), _defer_by=defer_by)


async def enqueue_push(user_ids: list[uuid.UUID], push: Push) -> None:
    await _enqueue("send_push_job", [str(user_id) for user_id in user_ids], dataclasses.asdict(push))
