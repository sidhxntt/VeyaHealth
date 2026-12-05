"""Shared dependencies: the database session and the signed-in user."""

from typing import Annotated

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.db import get_session
from app.models import RefreshToken, User
from app.security.tokens import InvalidToken, decode_access_claims
from app.services import sessions

SessionDep = Annotated[AsyncSession, Depends(get_session)]

_bearer = HTTPBearer(auto_error=False)


async def current_user(
    session: SessionDep,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> User:
    unauthorized = HTTPException(status.HTTP_401_UNAUTHORIZED, "Sign in again", headers={"WWW-Authenticate": "Bearer"})
    if credentials is None:
        raise unauthorized
    try:
        user_id, family_id = decode_access_claims(credentials.credentials)
    except InvalidToken:
        raise unauthorized from None
    # Checked in the last minute: no database reads (see app.services.sessions).
    if family_id is not None and (user := await sessions.cached(session, user_id, family_id)) is not None:
        return user
    user = await session.get(User, user_id)
    if user is None:
        raise unauthorized
    # Signed out (or the sign-in was revoked): its access tokens stop working now, not when they expire.
    if family_id is not None:
        live = await session.scalar(
            select(RefreshToken.id).where(RefreshToken.family_id == family_id, RefreshToken.revoked_at.is_(None)).limit(1)
        )
        if live is None:
            raise unauthorized
        await sessions.remember(user, family_id)
    return user


CurrentUser = Annotated[User, Depends(current_user)]
