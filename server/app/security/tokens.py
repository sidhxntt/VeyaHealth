"""Access tokens (short-lived JWTs) and refresh tokens (opaque, hashed, rotating)."""

import hashlib
import secrets
import uuid
from datetime import UTC, datetime, timedelta

import jwt

from app.config import get_settings

ALGORITHM = "HS256"
ISSUER = "veyahealth"


class InvalidToken(Exception):
    pass


def create_access_token(user_id: uuid.UUID, family_id: uuid.UUID | None = None) -> tuple[str, int]:
    """`family_id`: the sign-in (refresh-token family) it belongs to, so signing out ends it at once instead of
    when it expires."""
    settings = get_settings()
    lifetime = settings.access_token_minutes * 60
    now = datetime.now(UTC)
    claims = {
        "sub": str(user_id),
        "iss": ISSUER,
        "typ": "access",
        "iat": now,
        "exp": now + timedelta(seconds=lifetime),
        "jti": uuid.uuid4().hex,
    }
    if family_id is not None:
        claims["fam"] = str(family_id)
    return jwt.encode(claims, settings.jwt_secret, algorithm=ALGORITHM), lifetime


def decode_access_token(token: str) -> uuid.UUID:
    return decode_access_claims(token)[0]


def decode_access_claims(token: str) -> tuple[uuid.UUID, uuid.UUID | None]:
    """The user and (for tokens that carry it) the sign-in family. Raises `InvalidToken`."""
    try:
        claims = jwt.decode(token, get_settings().jwt_secret, algorithms=[ALGORITHM], issuer=ISSUER, options={"require": ["exp", "sub"]})
    except jwt.PyJWTError as error:
        raise InvalidToken(str(error)) from error
    if claims.get("typ") != "access":
        raise InvalidToken("not an access token")
    try:
        user_id = uuid.UUID(claims["sub"])
        family = claims.get("fam")
        return user_id, uuid.UUID(family) if family else None
    except (ValueError, TypeError) as error:
        raise InvalidToken("bad subject") from error


def new_refresh_token() -> tuple[str, str]:
    """A new refresh token and its hash (only the hash is stored)."""
    token = secrets.token_urlsafe(48)
    return token, hash_token(token)


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def token_user(token: str) -> uuid.UUID | None:
    """Whose access token this is, even if it has expired (it's usually a while since the app last opened). Only for
    counting app opens: never for access."""
    try:
        claims = jwt.decode(token, get_settings().jwt_secret, algorithms=[ALGORITHM], issuer=ISSUER, options={"verify_exp": False})
        return uuid.UUID(claims["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        return None
