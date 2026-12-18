"""Checks identity tokens from Sign in with Apple and Google Sign-In against
the providers' published keys (cached), and returns who signed in."""

import asyncio
import hashlib
from dataclasses import dataclass

import jwt
from jwt import PyJWKClient

from app.config import get_settings

APPLE_KEYS = "https://appleid.apple.com/auth/keys"
APPLE_ISSUER = "https://appleid.apple.com"
GOOGLE_KEYS = "https://www.googleapis.com/oauth2/v3/certs"
GOOGLE_ISSUERS = ("https://accounts.google.com", "accounts.google.com")


class IdentityError(Exception):
    pass


class IdentityUnavailable(IdentityError):
    """Apple's or Google's keys couldn't be fetched: nothing is wrong with the sign-in, it can't be checked now."""


# PyJWT raises this when the provider's key page can't be reached (older versions only have the general error).
_KEYS_UNREACHABLE = getattr(jwt, "PyJWKClientConnectionError", None)


@dataclass(frozen=True)
class VerifiedIdentity:
    provider: str
    subject: str
    email: str | None
    email_verified: bool


_clients: dict[str, PyJWKClient] = {}


def _client(url: str) -> PyJWKClient:
    if url not in _clients:
        _clients[url] = PyJWKClient(url, cache_keys=True, lifespan=3600, timeout=10)
    return _clients[url]


def _decode(token: str, keys_url: str, audience: list[str], issuers: tuple[str, ...]) -> dict:
    if not audience:
        raise IdentityError("This sign-in method isn't configured on the server")
    try:
        key = _client(keys_url).get_signing_key_from_jwt(token)
        claims = jwt.decode(token, key.key, algorithms=["RS256"], audience=audience, options={"require": ["exp", "iat", "sub", "iss"]})
    except jwt.PyJWTError as error:
        if _KEYS_UNREACHABLE is not None and isinstance(error, _KEYS_UNREACHABLE):
            raise IdentityUnavailable("Sign-in can't be checked right now. Try again in a moment.") from error
        raise IdentityError(f"Invalid identity token: {error}") from error
    if claims.get("iss") not in issuers:
        raise IdentityError("Invalid identity token issuer")
    return claims


def _truthy(value: object) -> bool:
    return value is True or value == "true"


async def verify_apple(identity_token: str, raw_nonce: str | None = None) -> VerifiedIdentity:
    claims = await asyncio.to_thread(_decode, identity_token, APPLE_KEYS, get_settings().apple_bundle_ids, (APPLE_ISSUER,))
    if raw_nonce is not None:
        # The app sends SHA-256(nonce) to Apple and the raw nonce here.
        if claims.get("nonce") != hashlib.sha256(raw_nonce.encode()).hexdigest():
            raise IdentityError("Nonce doesn't match")
    return VerifiedIdentity("apple", claims["sub"], claims.get("email"), _truthy(claims.get("email_verified")))


async def verify_google(id_token: str, nonce: str | None = None) -> VerifiedIdentity:
    claims = await asyncio.to_thread(_decode, id_token, GOOGLE_KEYS, get_settings().google_client_ids, GOOGLE_ISSUERS)
    if nonce is not None and claims.get("nonce") != nonce:
        raise IdentityError("Nonce doesn't match")
    return VerifiedIdentity("google", claims["sub"], claims.get("email"), _truthy(claims.get("email_verified")))
