"""Sign in with Apple or Google, refresh, and sign out."""

from fastapi import APIRouter, Depends, HTTPException, Request, status

from app.api.deps import SessionDep
from app.config import get_settings
from app.schemas.auth import AppleSignIn, DevSignIn, GoogleSignIn, RefreshRequest, SignOutRequest, TokenPair
from app.security import apple
from app.security.identity import IdentityError, IdentityUnavailable, VerifiedIdentity, verify_apple, verify_google
from app.services import accounts, ratelimit

router = APIRouter(prefix="/v1/auth", tags=["auth"])


def client_address(request: Request) -> str:
    """The address the request came from. Behind the host's proxy (Railway) every request arrives from the proxy, so
    this takes the last X-Forwarded-For entry: the one the proxy added, which a client can't forge (anything it
    sends itself comes before it). Without the header, the connection's own address."""
    forwarded = request.headers.get("x-forwarded-for", "")
    hops = [hop.strip() for hop in forwarded.split(",") if hop.strip()]
    if hops:
        return hops[-1]
    return request.client.host if request.client else "unknown"


async def _limit(request: Request) -> None:
    """Sign-in endpoints: 30 tries per 15 minutes per address, counted in Redis so every API instance shares it."""
    client = client_address(request)
    if not await ratelimit.allow_window(f"auth:{client}", 30, 15 * 60):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many sign-in attempts. Try again in a few minutes.")


@router.post("/apple", response_model=TokenPair, dependencies=[Depends(_limit)])
async def sign_in_with_apple(body: AppleSignIn, session: SessionDep) -> TokenPair:
    """Apple's identity token, the raw nonce the app hashed into the request, and the one-time authorization code,
    which is swapped for Apple's refresh token so the sign-in can be revoked if the account is deleted."""
    try:
        identity = await verify_apple(body.identity_token, body.nonce)
    except IdentityUnavailable as error:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(error), headers={"Retry-After": "5"}) from None
    except IdentityError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None
    refresh = await apple.exchange_code(body.authorization_code) if body.authorization_code else None
    return await accounts.sign_in(session, identity, body.name, body.device_name, apple_refresh_token=refresh)


@router.post("/google", response_model=TokenPair, dependencies=[Depends(_limit)])
async def sign_in_with_google(body: GoogleSignIn, session: SessionDep) -> TokenPair:
    try:
        identity = await verify_google(body.id_token, body.nonce)
    except IdentityUnavailable as error:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, str(error), headers={"Retry-After": "5"}) from None
    except IdentityError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None
    return await accounts.sign_in(session, identity, None, body.device_name)


@router.post("/dev", response_model=TokenPair, include_in_schema=get_settings().is_dev)
async def sign_in_for_development(body: DevSignIn, session: SessionDep) -> TokenPair:
    """Local development only: signs in by email with no provider. Off in production."""
    if not get_settings().is_dev:
        raise HTTPException(status.HTTP_404_NOT_FOUND)
    identity = VerifiedIdentity("dev", body.email.lower(), body.email.lower(), True)
    return await accounts.sign_in(session, identity, body.name, "dev")


@router.post("/refresh", response_model=TokenPair)
async def refresh_tokens(body: RefreshRequest, session: SessionDep) -> TokenPair:
    """A new pair for a refresh token. 401 only when the sign-in is over (signed out, expired, revoked or reused
    after its grace window): the app signs in again then, and keeps its session through anything else."""
    try:
        return await accounts.refresh(session, body.refresh_token)
    except accounts.RefreshError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None


@router.post("/sign-out", status_code=status.HTTP_204_NO_CONTENT)
async def sign_out(body: SignOutRequest, session: SessionDep) -> None:
    """Ends this device's sign-in, and with `device_token` stops pushes to the phone. Safe to send again."""
    await accounts.sign_out(session, body.refresh_token, body.device_token)
