"""The background worker: `arq app.worker.WorkerSettings`.

Jobs: reading uploaded documents, sending pushes, and the nightly cleanup (03:30 India time). Finished jobs are kept
for a week, so /admin can list what failed and run it again.

Documents are read from their own queue (`jobs.DOCUMENTS_QUEUE`) by a second arq worker in this process, one
document per CPU (`DOCUMENT_JOBS`): text recognition keeps a CPU busy, so four at once on a one-CPU worker only made
each four times slower. Pushes, the sweep and the cleanup run from the default queue and never wait behind scans. The worker serves its own /metrics on METRICS_PORT
(9464) for Prometheus: inside the private network only, never published; with METRICS_TOKEN set it needs the token.
"""

import asyncio
import contextlib
import functools
import logging
import math
import os
import uuid
from collections.abc import Awaitable, Callable
from datetime import UTC, datetime, timedelta
from pathlib import Path
from typing import Any

from arq import cron, func
from arq.connections import RedisSettings
from arq.worker import Worker
from sqlalchemy import delete, or_

from app.config import get_settings
from app.db import SessionLocal
from app.models import AiUsage, IdempotencyKey, RefreshToken
from app.observability import logs, metrics, sentry
from app.services import jobs, magazine, push, sync
from app.services.documents.pipeline import process_document, reread_quiet, sweep_stuck
from app.services.usage import today

log = logging.getLogger(__name__)

logs.setup("worker")
sentry.init("worker")

MAX_TRIES = 2
JOB_TIMEOUT = 180
# Finished jobs (and why they failed) stay a week for /admin/jobs.
KEEP_RESULT = 7 * 24 * 3600


def cpus(cpu_max: str = "/sys/fs/cgroup/cpu.max") -> int:
    """CPUs this process may use: its container's quota when it has one ("150000 100000" is one and a half, so 1),
    otherwise the CPUs it may run on. Never less than 1."""
    try:
        quota, period = Path(cpu_max).read_text().split()[:2]
        if quota != "max":
            return max(1, math.floor(int(quota) / int(period)))
    except (OSError, ValueError):
        pass
    return max(1, os.process_cpu_count() or 1)


# A host that doesn't give the container a CPU quota shows all of its CPUs: never more than this many at once then,
# since each reading also holds a few hundred MB.
AUTO_DOCUMENT_JOBS_MAX = 4


def document_jobs() -> int:
    """Documents read at once: `DOCUMENT_JOBS`, or one per CPU (at most `AUTO_DOCUMENT_JOBS_MAX`)."""
    return get_settings().document_jobs or min(cpus(), AUTO_DOCUMENT_JOBS_MAX)


def _observed(job: Callable[..., Awaitable[Any]]) -> Callable[..., Awaitable[Any]]:
    """Counts each run by outcome, and reports a job to Sentry once it has used up its retries (never its data)."""

    @functools.wraps(job)
    async def run(ctx: dict, *args: Any) -> Any:
        try:
            result = await job(ctx, *args)
        except Exception as error:
            metrics.jobs.labels(task=job.__name__, result="failed").inc()
            log.exception("job %s failed (try %s)", job.__name__, ctx.get("job_try"))
            if ctx.get("job_try", 1) >= MAX_TRIES:
                sentry.report(error, job=job.__name__, tries=str(ctx.get("job_try", 1)))
            raise
        metrics.jobs.labels(task=job.__name__, result="completed").inc()
        return result

    return run


@_observed
async def process_document_job(ctx: dict, document_id: str) -> str:
    return await process_document(uuid.UUID(document_id))


@_observed
async def magazine_job(ctx: dict) -> str:
    """Writes this week's health magazine from the web if it isn't written yet (checked every hour, so a failed
    write is tried again; see magazine.write_issue for the weekly cap)."""
    return await magazine.write_issue()


@_observed
async def sweep_documents_job(ctx: dict) -> dict:
    """Every 5 minutes: documents stuck "processing" for over 10 minutes (the worker was down, restarted mid-reading,
    or Redis was down when they were uploaded) are queued again, and given up on after a few tries. And documents
    read without all their pages, whose later pages have stopped coming, are read again (`reread_quiet`)."""
    swept = await sweep_stuck()
    return {**swept, "reread": await reread_quiet()}


@_observed
async def send_push_job(ctx: dict, user_ids: list[str], message: dict) -> dict:
    """A message or id that doesn't parse is logged and skipped, never retried: it would fail the same way again."""
    wanted = push.from_queue(message)
    if wanted is None:
        log.warning("push job skipped: its message isn't a push")
        return {"sent": 0, "failed": 0, "removed": 0, "skipped": len(user_ids) if isinstance(user_ids, list) else 0}
    ids: list[uuid.UUID] = []
    for user_id in user_ids if isinstance(user_ids, list) else []:
        try:
            ids.append(uuid.UUID(str(user_id)))
        except ValueError:
            log.warning("push job skipped an id that isn't a user id")
    async with SessionLocal() as session:
        result = await push.send(session, ids, wanted) if ids else push.Result()
    return {"sent": result.sent, "failed": result.failed, "removed": result.removed, "skipped": result.skipped}


@_observed
async def cleanup_job(ctx: dict) -> dict:
    """Clears rows only needed for a while, so these tables don't grow forever: Idempotency-Key replies after their
    24 hours, refresh tokens a week after they expired or were revoked (kept that long to spot a replayed one),
    Care+ token counts after 90 days (the cap only reads today's), and deletion tombstones after 400 days (phones
    that synced since have long dropped those records)."""
    now = datetime.now(UTC)
    async with SessionLocal() as session:
        keys = await session.execute(delete(IdempotencyKey).where(IdempotencyKey.created_at < now - timedelta(days=1)))
        tokens = await session.execute(
            delete(RefreshToken).where(
                or_(RefreshToken.expires_at < now - timedelta(days=7), RefreshToken.revoked_at < now - timedelta(days=7))
            )
        )
        usage = await session.execute(delete(AiUsage).where(AiUsage.day < today() - timedelta(days=90)))
        await session.commit()
        tombstones = await sync.purge_tombstones(session)
    removed = {"idempotency_keys": keys.rowcount, "refresh_tokens": tokens.rowcount, "ai_usage": usage.rowcount, "tombstones": tombstones}
    log.info("cleanup done: %s", removed)
    return removed


async def _metrics(reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
    """A tiny HTTP server for GET /metrics (the worker serves nothing else)."""
    try:
        request = (await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 5)).decode("latin-1")
        line, *headers = request.split("\r\n")
        token = get_settings().metrics_token
        authorization = next((h.split(":", 1)[1].strip() for h in headers if h.lower().startswith("authorization:")), "")
        if not line.startswith("GET /metrics"):
            status, body, kind = "404 Not Found", b"", "text/plain"
        elif token and authorization != f"Bearer {token}":
            status, body, kind = "401 Unauthorized", b"", "text/plain"
        else:
            status, body, kind = "200 OK", metrics.render(), metrics.CONTENT_TYPE
        writer.write(
            f"HTTP/1.1 {status}\r\nContent-Type: {kind}\r\nContent-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode() + body
        )
        await writer.drain()
    except (TimeoutError, asyncio.IncompleteReadError, ConnectionError):
        pass
    finally:
        writer.close()


async def _watch_queue(redis: Any) -> None:
    while True:
        try:
            for name, queue in jobs.QUEUES.items():
                metrics.queue_jobs.labels(queue=name).set(await redis.zcard(queue))
        except Exception:
            log.debug("couldn't read the queue length", exc_info=True)
        await asyncio.sleep(15)


def documents_worker() -> Worker:
    """The second worker: documents only, from their own queue, with its own Redis connection."""
    return Worker(
        [process_document_job],
        queue_name=jobs.DOCUMENTS_QUEUE,
        redis_settings=WorkerSettings.redis_settings,
        handle_signals=False,
        max_jobs=document_jobs(),
        job_timeout=JOB_TIMEOUT,
        max_tries=MAX_TRIES,
        keep_result=KEEP_RESULT,
    )


async def startup(ctx: dict) -> None:
    ctx["metrics_server"] = await asyncio.start_server(_metrics, "0.0.0.0", get_settings().metrics_port)  # noqa: S104
    ctx["queue_watch"] = asyncio.create_task(_watch_queue(ctx["redis"]))
    ctx["documents"] = documents_worker()
    ctx["documents_task"] = asyncio.create_task(ctx["documents"].async_run())
    log.info(
        "worker running: push, cleanup (03:30 IST), documents %d at a time; metrics on :%s/metrics",
        document_jobs(),
        get_settings().metrics_port,
    )


async def shutdown(ctx: dict) -> None:
    if server := ctx.get("metrics_server"):
        server.close()
    if task := ctx.get("queue_watch"):
        task.cancel()
    if documents := ctx.get("documents"):
        # Stops taking documents; one being read is cancelled and read again after the restart (arq retries it).
        with contextlib.suppress(asyncio.CancelledError):
            await documents.close()
    await push.close()


class WorkerSettings:
    # process_document_job is also here for documents queued on the default queue before it had its own.
    functions = [
        send_push_job,
        cleanup_job,
        sweep_documents_job,
        process_document_job,
        # Searching the web and writing an issue takes a few minutes, longer than other jobs may.
        func(magazine_job, timeout=600, max_tries=1),
    ]
    # 03:30 India time is 22:00 UTC, when hardly anyone is using the app.
    cron_jobs = [
        cron(cleanup_job, hour={22}, minute={0}, run_at_startup=False),
        # Documents stuck "processing": checked every 5 minutes, and once at startup (after a restart).
        cron(sweep_documents_job, minute=set(range(0, 60, 5)), run_at_startup=True),
        # The health magazine: checked every hour (:30 India time) and at startup. A week's issue is written in its
        # first run (Monday 00:30 India time); the other runs only look and find it there.
        cron(magazine_job, minute={0}, run_at_startup=True, timeout=600),
    ]
    on_startup = startup
    on_shutdown = shutdown
    redis_settings = RedisSettings.from_dsn(get_settings().redis_url)
    # Pushes and the cleanup mostly wait on the network and the database, so several run at once.
    max_jobs = 10
    job_timeout = JOB_TIMEOUT
    max_tries = MAX_TRIES
    keep_result = KEEP_RESULT
