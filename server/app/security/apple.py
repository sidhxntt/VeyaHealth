"""Sign in with Apple, server side: swapping the app's one-time authorization code for Apple's refresh token, and
revoking it when the account is deleted (App Store rule 5.1.1(v)). Both need the Sign in with Apple key
(APPLE_SIGNIN_KEY_ID, and APPLE_SIGNIN_KEY or APPLE_SIGNIN_KEY_PATH) and the team (APPLE_TEAM_ID); without them
sign-in still works and these quietly do nothing.
"""

import logging
import time

import httpx
import jwt

from app.config import get_settings

log = logging.getLogger(__name__)

APPLE = "https://appleid.apple.com"


def ready() -> bool:
    settings = get_settings()
    return bool(settings.apple_team_id and settings.apple_signin_key_id and settings.apple_signin_key_text)


def _client_secret() -> str:
    """The short-lived client secret Apple's token endpoints want: a JWT signed with the Sign in with Apple key."""
    settings = get_settings()
    now = int(time.time())
    return jwt.encode(
        {"iss": settings.apple_team_id, "iat": now, "exp": now + 300, "aud": APPLE, "sub": settings.apple_bundle_ids[0]},
        settings.apple_signin_key_text,
        algorithm="ES256",
        headers={"kid": settings.apple_signin_key_id},
    )


async def _form(path: str, fields: dict[str, str]) -> httpx.Response | None:
    body = {"client_id": get_settings().apple_bundle_ids[0], "client_secret": _client_secret(), **fields}
    try:
        async with httpx.AsyncClient(timeout=10) as client:
            return await client.post(f"{APPLE}{path}", data=body)
    except httpx.HTTPError as error:
        log.warning("apple %s unreachable: %s", path, type(error).__name__)
        return None


async def exchange_code(code: str) -> str | None:
    """Apple's refresh token for the app's one-time code, kept only to revoke on delete. None if not set up or
    Apple refused (sign-in goes ahead either way)."""
    if not ready():
        return None
    reply = await _form("/auth/token", {"code": code, "grant_type": "authorization_code"})
    if reply is None or reply.status_code != 200:
        log.warning("apple code exchange failed: %s", reply.status_code if reply is not None else "unreachable")
        return None
    return reply.json().get("refresh_token")


async def revoke(refresh_token: str) -> bool:
    """Tells Apple to forget this app's sign-in for the person. Best effort: failures are logged."""
    if not ready():
        return False
    reply = await _form("/auth/revoke", {"token": refresh_token, "token_type_hint": "refresh_token"})
    ok = reply is not None and reply.status_code == 200
    if not ok:
        log.warning("apple revoke failed: %s", reply.status_code if reply is not None else "unreachable")
    return ok
