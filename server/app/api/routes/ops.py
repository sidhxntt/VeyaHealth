"""For whoever runs Veya Health, not the app: Prometheus metrics, and /admin (background jobs that failed, and one
account at a glance, to help someone whose sync is stuck).

- `/metrics` needs `Authorization: Bearer <METRICS_TOKEN>` when that's set; without it it's open in development and
  doesn't exist in production.
- `/admin/*` needs `Authorization: Bearer <ADMIN_TOKEN>`; without ADMIN_TOKEN set it doesn't exist. Every call is
  logged ("admin"). It shows counts and states only, never records, documents or anything read from them.
"""

import hmac
import logging
import uuid
from datetime import UTC, datetime
from typing import Annotated, Literal

from arq.jobs import JobStatus
from fastapi import APIRouter, Depends, Header, HTTPException, Query, Request, Response, status
from sqlalchemy import func, select

from app.api.deps import SessionDep
from app.config import get_settings
from app.models import Device, Document, Identity, Record, RefreshToken, User
from app.observability import metrics
from app.services import jobs, ratelimit, usage

log = logging.getLogger(__name__)

router = APIRouter(include_in_schema=False)


def _same(given: str | None, expected: str) -> bool:
    return bool(given) and hmac.compare_digest((given or "").removeprefix("Bearer ").encode(), expected.encode())


@router.get("/metrics")
async def prometheus(authorization: Annotated[str | None, Header()] = None) -> Response:
    settings = get_settings()
    if settings.metrics_token:
        if not _same(authorization, settings.metrics_token):
            return Response(status_code=status.HTTP_401_UNAUTHORIZED)
    elif not settings.is_dev:
        return Response(status_code=status.HTTP_404_NOT_FOUND)
    return Response(metrics.render(), media_type=metrics.CONTENT_TYPE)


async def _admin(request: Request, authorization: Annotated[str | None, Header()] = None) -> None:
    token = get_settings().admin_token
    if not token:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Not Found")
    client = request.client.host if request.client else "unknown"
    if not await ratelimit.allow_window(f"admin:{client}", 30, 15 * 60):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many tries")
    if not _same(authorization, token):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Unauthorized")
    log.info("admin %s %s", request.method, request.url.path, extra={"admin": True, "ip": client})


admin = APIRouter(prefix="/admin", dependencies=[Depends(_admin)], include_in_schema=False)


@admin.get("/jobs")
async def list_jobs(state: Literal["failed", "queued", "completed"] = "failed", limit: Annotated[int, Query(ge=1, le=200)] = 50) -> dict:
    """Background jobs, newest first: what ran, whether it worked, and why not. Finished jobs are kept for a week."""
    redis = await jobs.pool()
    if state == "queued":
        queued = [job for queue in jobs.QUEUES.values() for job in await redis.queued_jobs(queue_name=queue)]
        return {
            "jobs": [{"id": job.job_id, "function": job.function, "enqueued_at": job.enqueue_time, "tries": job.job_try} for job in queued][
                :limit
            ]
        }
    results = sorted(await redis.all_job_results(), key=lambda result: result.finish_time, reverse=True)
    wanted = [result for result in results if result.success == (state == "completed")]
    return {
        "jobs": [
            {
                "id": result.job_id,
                "function": result.function,
                "tries": result.job_try,
                "enqueued_at": result.enqueue_time,
                "finished_at": result.finish_time,
                # The error's type only: its message could quote what was being processed.
                "error": None if result.success else type(result.result).__name__,
            }
            for result in wanted[:limit]
        ]
    }


@admin.post("/jobs/{job_id}/retry")
async def retry_job(job_id: str) -> dict:
    """Runs a failed job again, with the same arguments, as a new job."""
    redis = await jobs.pool()
    result = next((r for r in await redis.all_job_results() if r.job_id == job_id), None)
    if result is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No such job (finished jobs are kept for a week)")
    if result.success:
        raise HTTPException(status.HTTP_409_CONFLICT, "That job worked; nothing to retry")
    job = await redis.enqueue_job(result.function, *result.args, _queue_name=jobs.queue_for(result.function), **result.kwargs)
    return {"retried": True, "job_id": job.job_id if job else None, "status": JobStatus.queued.value}


@admin.get("/users/{user_id}")
async def user_at_a_glance(user_id: uuid.UUID, session: SessionDep) -> dict:
    """One account: its sign-ins, live sessions, phones, how many records of each kind it has synced, its documents
    by state, and Care+ tokens over the last week. Never the records themselves."""
    user = await session.get(User, user_id)
    if user is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No such account")
    now = datetime.now(UTC)
    providers = (await session.scalars(select(Identity.provider).where(Identity.user_id == user.id))).all()
    sessions = await session.scalar(
        select(func.count())
        .select_from(RefreshToken)
        .where(
            RefreshToken.user_id == user.id,
            RefreshToken.revoked_at.is_(None),
            RefreshToken.used_at.is_(None),
            RefreshToken.expires_at > now,
        )
    )
    devices = (
        await session.execute(select(Device.environment, Device.created_at, Device.updated_at).where(Device.user_id == user.id))
    ).all()
    records = (
        await session.execute(
            select(Record.kind, func.count()).where(Record.user_id == user.id, Record.deleted.is_(False)).group_by(Record.kind)
        )
    ).all()
    documents = (
        await session.execute(select(Document.status, func.count()).where(Document.user_id == user.id).group_by(Document.status))
    ).all()
    return {
        "user": {"id": user.id, "created_at": user.created_at, "last_seen_at": user.last_seen_at, "has_email": bool(user.email)},
        "providers": sorted(set(providers)),
        "sessions": sessions or 0,
        "devices": [{"environment": d.environment, "created_at": d.created_at, "last_registered_at": d.updated_at} for d in devices],
        "records": {kind: count for kind, count in records},
        "documents": {state: count for state, count in documents},
        "care_tokens": [
            {"day": row.day, "input": row.input_tokens, "output": row.output_tokens} for row in await usage.usage_rows(session, user.id)
        ],
    }
