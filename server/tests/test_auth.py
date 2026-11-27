import hashlib
import time
import uuid

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from httpx import AsyncClient
from sqlalchemy import func, select

from app.db import SessionLocal
from app.models import Record, User
from app.security import identity
from tests.conftest import bearer, sign_in

KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)


class _Key:
    key = KEY.public_key()


class _Keys:
    def get_signing_key_from_jwt(self, token: str) -> _Key:
        return _Key()


@pytest.fixture(autouse=True)
def fake_jwks(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(identity, "_client", lambda url: _Keys())


def provider_token(iss: str, aud: str, sub: str = "000123.abc", **extra: object) -> str:
    now = int(time.time())
    claims = {"iss": iss, "aud": aud, "sub": sub, "iat": now, "exp": now + 600, "email": "p@example.com", "email_verified": "true", **extra}
    return jwt.encode(claims, KEY, algorithm="RS256", headers={"kid": "test"})


async def test_dev_sign_in_and_me(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    assert tokens["is_new_user"] is True
    me = (await client.get("/v1/me", headers=bearer(tokens))).json()
    assert me["email"] == "priyanka@example.com"
    assert me["display_name"] == "Priyanka"
    assert me["providers"] == ["dev"]
    again = await sign_in(client)
    assert again["is_new_user"] is False
    assert again["user_id"] == tokens["user_id"]


async def test_requires_a_valid_token(client: AsyncClient) -> None:
    assert (await client.get("/v1/me")).status_code == 401
    assert (await client.get("/v1/me", headers={"Authorization": "Bearer nope"})).status_code == 401
    tokens = await sign_in(client)
    forged = jwt.encode(
        {"sub": tokens["user_id"], "typ": "access", "iss": "veyawell", "exp": int(time.time()) + 60}, "x" * 40, algorithm="HS256"
    )
    assert (await client.get("/v1/me", headers={"Authorization": f"Bearer {forged}"})).status_code == 401


async def test_refresh_rotates_and_reuse_revokes(client: AsyncClient) -> None:
    first = await sign_in(client)
    second = (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).json()
    assert second["refresh_token"] != first["refresh_token"]
    assert (await client.get("/v1/me", headers=bearer(second))).status_code == 200
    # Using the old one again looks like theft: the whole sign-in is revoked.
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).status_code == 401
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": second["refresh_token"]})).status_code == 401


async def test_sign_out_revokes_refresh(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    assert (await client.post("/v1/auth/sign-out", json={"refresh_token": tokens["refresh_token"]})).status_code == 204
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})).status_code == 401


async def test_sign_in_with_apple(client: AsyncClient) -> None:
    nonce = "a-random-nonce-1234567890"
    token = provider_token(identity.APPLE_ISSUER, "com.invytt.veyawell", nonce=hashlib.sha256(nonce.encode()).hexdigest())
    response = await client.post("/v1/auth/apple", json={"identity_token": token, "nonce": nonce, "name": "Sid"})
    assert response.status_code == 200, response.text
    me = (await client.get("/v1/me", headers=bearer(response.json()))).json()
    assert me["providers"] == ["apple"]
    assert me["display_name"] == "Sid"


@pytest.mark.parametrize(
    ("iss", "aud", "nonce"),
    [
        ("https://evil.example.com", "com.invytt.veyawell", None),
        ("https://appleid.apple.com", "com.someone.else", None),
        ("https://appleid.apple.com", "com.invytt.veyawell", "wrong-nonce-0000000000"),
    ],
)
async def test_apple_rejects_bad_tokens(client: AsyncClient, iss: str, aud: str, nonce: str | None) -> None:
    token = provider_token(iss, aud, nonce=hashlib.sha256(b"real-nonce").hexdigest())
    response = await client.post("/v1/auth/apple", json={"identity_token": token, "nonce": nonce})
    assert response.status_code == 401


async def test_sign_in_with_google(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    from app.config import get_settings

    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios-client.apps.googleusercontent.com"])
    token = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="1098")
    response = await client.post("/v1/auth/google", json={"id_token": token})
    assert response.status_code == 200, response.text
    assert (await client.get("/v1/me", headers=bearer(response.json()))).json()["providers"] == ["google"]


async def test_delete_account_removes_everything(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    change = {"kind": "symptom_note", "id": "n1", "updated_at": "2026-11-17T10:00:00Z", "payload": {"text": "Headache"}}
    await client.post("/v1/sync/push", json={"changes": [change]}, headers=bearer(tokens))
    assert (await client.delete("/v1/me", headers=bearer(tokens))).status_code == 204
    async with SessionLocal() as session:
        assert await session.get(User, uuid.UUID(tokens["user_id"])) is None
        assert await session.scalar(select(func.count()).select_from(Record)) == 0
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 401
