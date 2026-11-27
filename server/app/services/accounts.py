"""Finding or creating people from a verified sign-in, and issuing tokens."""

import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models import Document, Identity, RefreshToken, User
from app.schemas.auth import TokenPair
from app.security.identity import VerifiedIdentity
from app.security.tokens import create_access_token, hash_token, new_refresh_token
from app.services import storage


class RefreshError(Exception):
    pass


async def sign_in(session: AsyncSession, identity: VerifiedIdentity, name: str | None, device_name: str | None) -> TokenPair:
    """The user for this identity (creating one the first time), with fresh tokens.

    TODO(link-accounts): found by provider and subject only, so the same person
    signing in with Apple and then Google gets two accounts. Add /v1/me/link/apple
    and /v1/me/link/google to attach a sign-in to the current account."""
    found = await session.scalar(select(Identity).where(Identity.provider == identity.provider, Identity.subject == identity.subject))
    is_new = found is None
    if found is None:
        user = User(email=identity.email, display_name=name)
        session.add(user)
        await session.flush()
        session.add(Identity(user_id=user.id, provider=identity.provider, subject=identity.subject, email=identity.email))
    else:
        user = await session.get_one(User, found.user_id)
        if identity.email and identity.email != found.email:
            found.email = identity.email
        if name and not user.display_name:
            user.display_name = name
    user.last_seen_at = datetime.now(UTC)
    pair = await issue_tokens(session, user.id, family_id=uuid.uuid4(), device_name=device_name)
    pair.is_new_user = is_new
    await session.commit()
    return pair


async def issue_tokens(session: AsyncSession, user_id: uuid.UUID, family_id: uuid.UUID, device_name: str | None) -> TokenPair:
    access, lifetime = create_access_token(user_id)
    refresh, digest = new_refresh_token()
    session.add(
        RefreshToken(
            user_id=user_id,
            family_id=family_id,
            token_hash=digest,
            expires_at=datetime.now(UTC) + timedelta(days=get_settings().refresh_token_days),
            device_name=device_name,
        )
    )
    return TokenPair(access_token=access, refresh_token=refresh, expires_in=lifetime, user_id=user_id)


async def refresh(session: AsyncSession, token: str) -> TokenPair:
    """Swaps a refresh token for a new pair. A token that was already used means
    it leaked: the whole family (that device's sign-in) is revoked."""
    now = datetime.now(UTC)
    stored = await session.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)).with_for_update())
    if stored is None or stored.revoked_at is not None or stored.expires_at <= now:
        raise RefreshError("Sign in again")
    if stored.used_at is not None:
        await session.execute(
            update(RefreshToken).where(RefreshToken.family_id == stored.family_id, RefreshToken.revoked_at.is_(None)).values(revoked_at=now)
        )
        await session.commit()
        raise RefreshError("Sign in again")
    stored.used_at = now
    pair = await issue_tokens(session, stored.user_id, family_id=stored.family_id, device_name=stored.device_name)
    user = await session.get(User, stored.user_id)
    if user is not None:
        user.last_seen_at = now
    await session.commit()
    return pair


async def sign_out(session: AsyncSession, token: str) -> None:
    """Revokes this device's sign-in (its whole refresh-token family)."""
    stored = await session.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)))
    if stored is not None:
        await session.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == stored.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=datetime.now(UTC))
        )
        await session.commit()


async def delete_account(session: AsyncSession, user: User) -> None:
    """Deletes the person and everything they stored: records, documents and
    their files, sign-ins and tokens (the database cascades from the user)."""
    keys = (await session.scalars(select(Document.storage_key).where(Document.user_id == user.id))).all()
    await session.delete(user)
    await session.commit()
    for key in keys:
        await storage.delete(key)
