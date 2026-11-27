"""Sign in with Apple or Google, refresh, and sign out."""

from fastapi import APIRouter, HTTPException, status

from app.api.deps import SessionDep
from app.config import get_settings
from app.schemas.auth import AppleSignIn, DevSignIn, GoogleSignIn, RefreshRequest, TokenPair
from app.security.identity import IdentityError, VerifiedIdentity, verify_apple, verify_google
from app.services import accounts

router = APIRouter(prefix="/v1/auth", tags=["auth"])


@router.post("/apple", response_model=TokenPair)
async def sign_in_with_apple(body: AppleSignIn, session: SessionDep) -> TokenPair:
    try:
        identity = await verify_apple(body.identity_token, body.nonce)
    except IdentityError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None
    return await accounts.sign_in(session, identity, body.name, body.device_name)


@router.post("/google", response_model=TokenPair)
async def sign_in_with_google(body: GoogleSignIn, session: SessionDep) -> TokenPair:
    try:
        identity = await verify_google(body.id_token)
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
    try:
        return await accounts.refresh(session, body.refresh_token)
    except accounts.RefreshError as error:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, str(error)) from None


@router.post("/sign-out", status_code=status.HTTP_204_NO_CONTENT)
async def sign_out(body: RefreshRequest, session: SessionDep) -> None:
    await accounts.sign_out(session, body.refresh_token)
