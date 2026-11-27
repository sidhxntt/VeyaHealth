"""Access tokens (short-lived JWTs) and refresh tokens (opaque, hashed, rotating)."""

import hashlib
import secrets
import uuid
from datetime import UTC, datetime, timedelta

import jwt

from app.config import get_settings

ALGORITHM = "HS256"
ISSUER = "veyawell"


class InvalidToken(Exception):
    pass


def create_access_token(user_id: uuid.UUID) -> tuple[str, int]:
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
    return jwt.encode(claims, settings.jwt_secret, algorithm=ALGORITHM), lifetime


def decode_access_token(token: str) -> uuid.UUID:
    try:
        claims = jwt.decode(token, get_settings().jwt_secret, algorithms=[ALGORITHM], issuer=ISSUER, options={"require": ["exp", "sub"]})
    except jwt.PyJWTError as error:
        raise InvalidToken(str(error)) from error
    if claims.get("typ") != "access":
        raise InvalidToken("not an access token")
    try:
        return uuid.UUID(claims["sub"])
    except ValueError as error:
        raise InvalidToken("bad subject") from error


def new_refresh_token() -> tuple[str, str]:
    """A new refresh token and its hash (only the hash is stored)."""
    token = secrets.token_urlsafe(48)
    return token, hash_token(token)


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()
