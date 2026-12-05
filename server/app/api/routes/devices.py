"""Phones registered for push notifications."""

from fastapi import APIRouter, HTTPException, status
from sqlalchemy import delete, func, select
from sqlalchemy.dialects.postgresql import insert

from app.api.deps import CurrentUser, SessionDep
from app.config import get_settings
from app.models import Device
from app.schemas.devices import DeviceIn, DeviceOut, TestPushOut
from app.services import jobs, push

router = APIRouter(prefix="/v1/devices", tags=["devices"])


@router.post("", response_model=DeviceOut, status_code=status.HTTP_201_CREATED)
async def register(body: DeviceIn, session: SessionDep, user: CurrentUser) -> DeviceOut:
    """Registers this phone for push. The app does it on every launch; a token moves to whoever signed in on the
    phone last."""
    token = body.token.lower()
    table = Device.__table__
    statement = insert(table).values(user_id=user.id, token=token, environment=body.environment)
    await session.execute(
        statement.on_conflict_do_update(
            index_elements=[table.c.token],
            set_={"user_id": user.id, "environment": body.environment, "updated_at": func.now()},
        )
    )
    await session.commit()
    return DeviceOut(environment=body.environment)


@router.post("/test", response_model=TestPushOut, include_in_schema=get_settings().is_dev)
async def test_push(session: SessionDep, user: CurrentUser) -> TestPushOut:
    """Development only: sends yourself a push, to check the phone and APNs end to end."""
    if not get_settings().is_dev:
        raise HTTPException(status.HTTP_404_NOT_FOUND)
    devices = await session.scalar(select(func.count()).select_from(Device).where(Device.user_id == user.id)) or 0
    await jobs.enqueue_push([user.id], push.Push(title="Test from Veya Health", body="Push notifications are working.", kind="test"))
    return TestPushOut(queued=True, devices=devices, apns=push.configured())


@router.delete("/{token}", status_code=status.HTTP_204_NO_CONTENT)
async def unregister(token: str, session: SessionDep, user: CurrentUser) -> None:
    """Stops pushes to this phone (sign out)."""
    await session.execute(delete(Device).where(Device.token == token.lower(), Device.user_id == user.id))
    await session.commit()
