"""Finding or creating people from a verified sign-in, and issuing tokens."""

import logging
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, select, text, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models import AccountMerge, Device, Document, IdempotencyKey, Identity, Record, RefreshToken, User
from app.models.record import record_seq
from app.schemas.auth import TokenPair
from app.security import apple
from app.security.identity import VerifiedIdentity
from app.security.tokens import create_access_token, hash_token, new_refresh_token
from app.services import sessions, storage, sync, usage

log = logging.getLogger(__name__)


class RefreshError(Exception):
    pass


async def sign_in(
    session: AsyncSession, identity: VerifiedIdentity, name: str | None, device_name: str | None, apple_refresh_token: str | None = None
) -> TokenPair:
    """The user for this identity (creating one the first time), with fresh tokens. Someone who signed up one way
    links the other from Edit profile (`link`), so both sign-ins open the same account."""
    found = await session.scalar(select(Identity).where(Identity.provider == identity.provider, Identity.subject == identity.subject))
    is_new = found is None
    if found is None:
        user = User(email=identity.email, display_name=name)
        session.add(user)
        await session.flush()
        found = Identity(user_id=user.id, provider=identity.provider, subject=identity.subject, email=identity.email)
        session.add(found)
        try:
            await session.flush()
        except IntegrityError:
            # The same first sign-in sent twice at once (a double tap, two phones): the other one made the account.
            await session.rollback()
            found = await session.scalar(
                select(Identity).where(Identity.provider == identity.provider, Identity.subject == identity.subject)
            )
            if found is None:
                raise
            is_new = False
            user = await session.get_one(User, found.user_id)
    else:
        user = await session.get_one(User, found.user_id)
        if identity.email and identity.email != found.email:
            found.email = identity.email
        if name and not user.display_name:
            user.display_name = name
    if apple_refresh_token:
        found.apple_refresh_token = apple_refresh_token
    user.last_seen_at = datetime.now(UTC)
    pair = await issue_tokens(session, user.id, family_id=uuid.uuid4(), device_name=device_name)
    pair.is_new_user = is_new
    await session.commit()
    if not is_new:
        await sessions.forget(users=[user.id])
    return pair


async def issue_tokens(session: AsyncSession, user_id: uuid.UUID, family_id: uuid.UUID, device_name: str | None) -> TokenPair:
    access, lifetime = create_access_token(user_id, family_id)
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
    merged = (await session.scalars(select(AccountMerge.merged_id).where(AccountMerge.into_id == user_id))).all()
    return TokenPair(access_token=access, refresh_token=refresh, expires_in=lifetime, user_id=user_id, merged_ids=list(merged))


async def refresh(session: AsyncSession, token: str) -> TokenPair:
    """Swaps a refresh token for a new pair. A token used again within `refresh_grace_seconds` gets the same new
    pair back: the reply was lost on the way, or two requests refreshed at once. Used again after that, it leaked:
    the whole family (that device's sign-in) is revoked."""
    now = datetime.now(UTC)
    grace = timedelta(seconds=get_settings().refresh_grace_seconds)
    stored = await session.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)).with_for_update())
    if stored is None or stored.revoked_at is not None or stored.expires_at <= now:
        raise RefreshError("Sign in again")
    if stored.used_at is not None:
        again = await _replay(session, stored, now, grace)
        if again is not None:
            await session.commit()
            return again
        await session.execute(
            update(RefreshToken).where(RefreshToken.family_id == stored.family_id, RefreshToken.revoked_at.is_(None)).values(revoked_at=now)
        )
        await session.commit()
        await sessions.forget(families=[stored.family_id])
        log.warning("refresh token reused after its grace window: sign-in revoked", extra={"user": str(stored.user_id)})
        raise RefreshError("Sign in again")
    stored.used_at = now
    pair = await issue_tokens(session, stored.user_id, family_id=stored.family_id, device_name=stored.device_name)
    stored.replacement = {"refresh_token": pair.refresh_token}
    # Earlier tokens of this sign-in past their window drop their copy of the pair they were swapped for.
    await session.execute(
        update(RefreshToken)
        .where(
            RefreshToken.family_id == stored.family_id,
            RefreshToken.id != stored.id,
            RefreshToken.replacement.is_not(None),
            RefreshToken.used_at < now - grace,
        )
        .values(replacement=None)
    )
    user = await session.get(User, stored.user_id)
    if user is not None:
        user.last_seen_at = now
    await session.commit()
    return pair


async def _replay(session: AsyncSession, stored: RefreshToken, now: datetime, grace: timedelta) -> TokenPair | None:
    """The pair `stored` was swapped for, when it was used within the grace window and that pair's sign-in is
    still live (a fresh access token with it)."""
    if stored.used_at is None or now - stored.used_at > grace or not stored.replacement:
        return None
    refresh = stored.replacement.get("refresh_token")
    if not isinstance(refresh, str):
        return None
    successor = await session.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(refresh)))
    if successor is None or successor.revoked_at is not None or successor.expires_at <= now:
        return None
    access, lifetime = create_access_token(stored.user_id, stored.family_id)
    merged = (await session.scalars(select(AccountMerge.merged_id).where(AccountMerge.into_id == stored.user_id))).all()
    return TokenPair(access_token=access, refresh_token=refresh, expires_in=lifetime, user_id=stored.user_id, merged_ids=list(merged))


async def sign_out(session: AsyncSession, token: str, device_token: str | None = None) -> None:
    """Revokes this device's sign-in (its whole refresh-token family) and, given the phone's push token, stops
    pushes to it. The app sends this again later when it signed out offline."""
    stored = await session.scalar(select(RefreshToken).where(RefreshToken.token_hash == hash_token(token)))
    if stored is not None:
        await session.execute(
            update(RefreshToken)
            .where(RefreshToken.family_id == stored.family_id, RefreshToken.revoked_at.is_(None))
            .values(revoked_at=datetime.now(UTC), replacement=None)
        )
        if device_token:
            await session.execute(delete(Device).where(Device.token == device_token, Device.user_id == stored.user_id))
        await session.commit()
        await sessions.forget(families=[stored.family_id])


class LinkConflict(Exception):
    """That sign-in already has its own account, and merging wasn't asked for."""

    def __init__(self, provider: str) -> None:
        self.provider = provider


async def check_link(session: AsyncSession, user: User, identity: VerifiedIdentity, merge: bool) -> None:
    """Raises `LinkConflict` if this sign-in has its own account and merging wasn't asked for. Checked before Apple's
    one-time code is swapped, so the app can resend the same code with `merge: true`."""
    owner = await session.scalar(
        select(Identity.user_id).where(Identity.provider == identity.provider, Identity.subject == identity.subject)
    )
    if owner is not None and owner != user.id and not merge:
        raise LinkConflict(identity.provider)


async def link(session: AsyncSession, user: User, identity: VerifiedIdentity, merge: bool, apple_refresh_token: str | None = None) -> None:
    """Attaches a sign-in to this account (someone who signed up with Google links Apple, or the other way round),
    so it opens this account instead of making a second one. If it already has its own account, `merge` moves that
    account into this one first; without it, `LinkConflict`."""
    found = await session.scalar(select(Identity).where(Identity.provider == identity.provider, Identity.subject == identity.subject))
    changed = [user.id]
    if found is not None and found.user_id != user.id:
        if not merge:
            raise LinkConflict(identity.provider)
        changed.append(found.user_id)
        await merge_accounts(session, into=user, from_id=found.user_id)
        found = await session.scalar(
            select(Identity)
            .where(Identity.provider == identity.provider, Identity.subject == identity.subject)
            .execution_options(populate_existing=True)
        )
    if found is None:
        found = Identity(user_id=user.id, provider=identity.provider, subject=identity.subject, email=identity.email)
        session.add(found)
    if apple_refresh_token:
        found.apple_refresh_token = apple_refresh_token
    if identity.email and not user.email:
        user.email = identity.email
    await session.commit()
    # The merged-away account's sign-ins end with its row; this one's email or name may have been filled in.
    await sessions.forget(users=changed)


async def merge_accounts(session: AsyncSession, into: User, from_id: uuid.UUID) -> None:
    """Moves the account `from_id` into `into`: someone who made two accounts (one with Apple, one with Google)
    links the second sign-in from the first and keeps everything in one.

    - Records move over. Where both have the same one, `into`'s stays; a deletion on `into` gives way to the other
      account's live copy. The profile and the settings merge key by key: `into`'s keys stay, and the other
      account's fill in the ones `into` doesn't have. Every moved record gets a new sequence number, so other
      devices pull it.
    - Documents, phones registered for push and sign-ins move over; the other account's sessions end (it's signed
      out everywhere), and its name and email fill in where `into` has none.
    - The other account is then deleted. Runs in the caller's transaction (committed by `link`).
    """
    other = await session.get(User, from_id)
    if other is None:
        return
    # Both people's sync waits (in id order, so two merges can't deadlock): sequence numbers stay in commit order.
    for user_id in sorted([into.id, from_id], key=sync.lock_key):
        await sync.lock_user(session, user_id)
    await _merge_profile_and_settings(session, into=into.id, from_id=from_id)
    # A deletion here gives way to the other account's live copy; otherwise this account's copy wins.
    await session.execute(
        text(
            "DELETE FROM records i WHERE i.user_id = :into AND i.deleted AND EXISTS "
            "(SELECT 1 FROM records f WHERE f.user_id = :other AND f.kind = i.kind AND f.client_id = i.client_id AND NOT f.deleted)"
        ),
        {"into": into.id, "other": from_id},
    )
    await session.execute(
        text(
            "DELETE FROM records f WHERE f.user_id = :other AND EXISTS "
            "(SELECT 1 FROM records i WHERE i.user_id = :into AND i.kind = f.kind AND i.client_id = f.client_id)"
        ),
        {"into": into.id, "other": from_id},
    )
    await session.execute(update(Record).where(Record.user_id == from_id).values(user_id=into.id, seq=record_seq.next_value()))
    # A page both accounts uploaded (same client id) would clash with the unique (user, client id): the moved
    # copy drops its client id.
    await session.execute(
        update(Document)
        .where(Document.user_id == from_id, Document.client_id.in_(select(Document.client_id).where(Document.user_id == into.id)))
        .values(client_id=None)
    )
    await session.execute(update(Document).where(Document.user_id == from_id).values(user_id=into.id))
    await session.execute(update(Device).where(Device.user_id == from_id).values(user_id=into.id))
    await session.execute(update(Identity).where(Identity.user_id == from_id).values(user_id=into.id))
    await session.execute(delete(RefreshToken).where(RefreshToken.user_id == from_id))
    await usage.merge_into(session, into.id, from_id)
    await session.execute(delete(IdempotencyKey).where(IdempotencyKey.user_id == from_id))
    if not into.email and other.email:
        into.email = other.email
    if not into.display_name and other.display_name:
        into.display_name = other.display_name
    # Remembered, so a phone still signed in to the other account keeps its unsynced changes when it signs in here
    # (`TokenPair.merged_ids`); accounts merged into the other one earlier now point here too.
    await session.execute(update(AccountMerge).where(AccountMerge.into_id == from_id).values(into_id=into.id))
    session.add(AccountMerge(merged_id=from_id, into_id=into.id))
    await session.delete(other)
    await session.flush()
    log.info("accounts merged", extra={"into": str(into.id), "merged": str(from_id)})


async def _merge_profile_and_settings(session: AsyncSession, into: uuid.UUID, from_id: uuid.UUID) -> None:
    """The other account's profile and settings keys fill in the ones `into` doesn't have (its own stay), so
    nothing set on either is dropped. The other account's rows are then removed with the rest of its duplicates."""
    for kind in sync.MERGED_KINDS:
        theirs = await session.scalar(
            select(Record).where(Record.user_id == from_id, Record.kind == kind, Record.client_id == "me", Record.deleted.is_(False))
        )
        if theirs is None or not theirs.payload:
            continue
        mine = await session.scalar(select(Record).where(Record.user_id == into, Record.kind == kind, Record.client_id == "me"))
        if mine is None or mine.deleted:
            continue  # Theirs moves over whole, like any record.
        payload = dict(mine.payload or {})
        times = dict(mine.key_times or {})
        their_times = theirs.key_times or {}
        added = False
        for key, value in theirs.payload.items():
            if key in payload:
                continue
            payload[key] = value
            times[key] = their_times.get(key, theirs.client_updated_at.isoformat())
            added = True
        if added:
            mine.payload = payload
            mine.key_times = times
            mine.seq = record_seq.next_value()
    await session.flush()


async def delete_account(session: AsyncSession, user: User) -> None:
    """Deletes the person and everything they stored: records, documents and
    their files, sign-ins and tokens (the database cascades from the user). Sign in with Apple is revoked first
    (App Store rule 5.1.1(v)); a failure there is logged and doesn't block the deletion."""
    tokens = (
        await session.scalars(select(Identity.apple_refresh_token).where(Identity.user_id == user.id, Identity.provider == "apple"))
    ).all()
    for token in tokens:
        if token:
            await apple.revoke(token)
    keys = (await session.scalars(select(Document.storage_key).where(Document.user_id == user.id))).all()
    await session.delete(user)
    await session.commit()
    await sessions.forget(users=[user.id])
    for key in keys:
        await storage.delete(key)
