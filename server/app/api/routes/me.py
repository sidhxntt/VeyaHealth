"""The signed-in person: who they are, their name, linking a second sign-in, and deleting the account."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import select

from app.api.deps import CurrentUser, SessionDep
from app.models import Identity
from app.schemas.auth import LinkApple, LinkGoogle, Me, MeUpdate
from app.security import apple
from app.security.identity import IdentityError, IdentityUnavailable, verify_apple, verify_google
from app.services import accounts, ratelimit, sessions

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
    await sessions.forget(users=[user.id])
    return await _me(session, user)


async def _limit(user: CurrentUser) -> None:
    if not await ratelimit.allow_window(f"link:{user.id}", 30, 15 * 60):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many tries. Try again in a few minutes.")


def _in_use(provider: str) -> HTTPException:
    """The app offers to merge: the same request again with `merge: true`."""
    what = "Apple Account" if provider == "apple" else "Google account"
    return HTTPException(
        status.HTTP_409_CONFLICT,
        {"code": f"{provider}_in_use", "message": f"This {what} already has its own Veya Health account.", "can_merge": True},
    )


@router.post("/link/apple", response_model=Me, dependencies=[Depends(_limit)])
async def link_apple(body: LinkApple, session: SessionDep, user: CurrentUser) -> Me:
    """Attaches Sign in with Apple to this account (say it was made with Google), so Apple opens it instead of
    making a second, empty one. If that Apple Account has its own account, 409 `apple_in_use`; with `merge: true`
    that account is moved into this one."""
    try:
        identity = await verify_apple(body.identity_token, body.nonce)
    except IdentityUnavailable as error:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(error), headers={"Retry-After": "5"}) from None
    except IdentityError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None
    try:
        await accounts.check_link(session, user, identity, body.merge)
        refresh = await apple.exchange_code(body.authorization_code) if body.authorization_code else None
        await accounts.link(session, user, identity, body.merge, apple_refresh_token=refresh)
    except accounts.LinkConflict as conflict:
        raise _in_use(conflict.provider) from None
    return await _me(session, user)


@router.post("/link/google", response_model=Me, dependencies=[Depends(_limit)])
async def link_google(body: LinkGoogle, session: SessionDep, user: CurrentUser) -> Me:
    """The same for Google: "Sign in with Google" then opens this account."""
    try:
        identity = await verify_google(body.id_token, body.nonce)
    except IdentityUnavailable as error:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(error), headers={"Retry-After": "5"}) from None
    except IdentityError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None
    try:
        await accounts.link(session, user, identity, body.merge)
    except accounts.LinkConflict as conflict:
        raise _in_use(conflict.provider) from None
    return await _me(session, user)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
async def delete_me(session: SessionDep, user: CurrentUser) -> None:
    """Deletes the account and everything in it, for good (App Store requirement)."""
    await accounts.delete_account(session, user)
