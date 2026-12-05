"""Liveness and readiness, for Docker and the load balancer."""

from fastapi import APIRouter, Response, status
from redis.exceptions import RedisError
from sqlalchemy import text

from app.api.deps import SessionDep
from app.services import ratelimit, storage

router = APIRouter(tags=["health"])


@router.get("/health")
async def health() -> dict:
    return {"status": "ok"}


@router.get("/health/ready")
async def ready(session: SessionDep, response: Response) -> dict:
    checks = {"database": "ok", "redis": "ok", "storage": "ok"}
    try:
        await session.execute(text("select 1"))
    except Exception:
        checks["database"] = "down"
    try:
        await ratelimit.redis().ping()
    except (RedisError, OSError):
        checks["redis"] = "down"
    if not await storage.ready():
        checks["storage"] = "down"
    if "down" in checks.values():
        response.status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    return checks
