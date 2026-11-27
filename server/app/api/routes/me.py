"""The signed-in person: who they are, their name, and deleting the account."""

from fastapi import APIRouter, status
from sqlalchemy import select

from app.api.deps import CurrentUser, SessionDep
from app.models import Identity
from app.schemas.auth import Me, MeUpdate
from app.services import accounts

router = APIRouter(prefix="/v1/me", tags=["me"])


async def _me(session: SessionDep, user: CurrentUser) -> Me:
    providers = (await session.scalars(select(Identity.provider).where(Identity.user_id == user.id))).all()
    return Me(id=user.id, email=user.email, display_name=user.display_name, providers=sorted(set(providers)), created_at=user.created_at)


@router.get("", response_model=Me)
async def get_me(session: SessionDep, user: CurrentUser) -> Me:
    return await _me(session, user)


@router.patch("", response_model=Me)
async def update_me(body: MeUpdate, session: SessionDep, user: CurrentUser) -> Me:
    if body.display_name is not None:
        user.display_name = body.display_name.strip() or None
    await session.commit()
    return await _me(session, user)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
async def delete_me(session: SessionDep, user: CurrentUser) -> None:
    """Deletes the account and everything in it, for good (App Store requirement)."""
    await accounts.delete_account(session, user)
