"""Sync endpoints: push changes, pull changes since a cursor."""

from typing import Annotated

from fastapi import APIRouter, Query

from app.api.deps import CurrentUser, SessionDep
from app.models.record import RecordKind
from app.schemas.sync import PullResponse, PushRequest, PushResponse
from app.services import sync

router = APIRouter(prefix="/v1/sync", tags=["sync"])


@router.post("/push", response_model=PushResponse)
async def push(body: PushRequest, session: SessionDep, user: CurrentUser) -> PushResponse:
    """Sends what changed on this device. Changes older than the server's copy
    are rejected with the server's copy, for the device to take; changes the
    server can't take are skipped and listed, and the rest still sync."""
    return await sync.push(session, user.id, body.changes, explicit_deletes=body.explicit_deletes)


@router.get("/pull", response_model=PullResponse)
async def pull(
    session: SessionDep,
    user: CurrentUser,
    since: Annotated[int, Query(ge=0, description="The cursor from the last pull (0 for everything)")] = 0,
    limit: Annotated[int, Query(ge=1, le=1000)] = 500,
    kind: Annotated[list[RecordKind] | None, Query(description="Only these kinds")] = None,
) -> PullResponse:
    """Everything that changed since `since`, oldest first. Keep pulling with
    the returned cursor while `has_more` is true."""
    return await sync.pull(session, user.id, since, limit, [k.value for k in kind] if kind else None)
