import asyncio
import hashlib
import time
import uuid

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from httpx import AsyncClient
from redis.exceptions import RedisError
from sqlalchemy import event, func, select

from app.config import get_settings
from app.db import SessionLocal, engine
from app.models import Device, Record, User
from app.security import identity
from app.services import accounts, sessions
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
        {"sub": tokens["user_id"], "typ": "access", "iss": "veyahealth", "exp": int(time.time()) + 60}, "x" * 40, algorithm="HS256"
    )
    assert (await client.get("/v1/me", headers={"Authorization": f"Bearer {forged}"})).status_code == 401


async def test_refresh_rotates_and_reuse_revokes(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    first = await sign_in(client)
    second = (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).json()
    assert second["refresh_token"] != first["refresh_token"]
    assert (await client.get("/v1/me", headers=bearer(second))).status_code == 200
    # Using the old one again after the grace window looks like theft: the whole sign-in is revoked.
    monkeypatch.setattr(get_settings(), "refresh_grace_seconds", 0)
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).status_code == 401
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": second["refresh_token"]})).status_code == 401
    # And its access tokens stop working at once.
    assert (await client.get("/v1/me", headers=bearer(second))).status_code == 401


async def test_a_lost_refresh_reply_gets_the_same_pair(client: AsyncClient) -> None:
    first = await sign_in(client)
    lost = (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).json()
    # The reply never arrived, so the phone sends the same token again: the same new pair, nothing revoked.
    again = await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})
    assert again.status_code == 200
    assert again.json()["refresh_token"] == lost["refresh_token"]
    assert (await client.get("/v1/me", headers=bearer(again.json()))).status_code == 200
    # The session carries on.
    third = await client.post("/v1/auth/refresh", json={"refresh_token": lost["refresh_token"]})
    assert third.status_code == 200


async def test_two_requests_refreshing_at_once_both_get_the_same_pair(client: AsyncClient) -> None:
    first = await sign_in(client)
    a, b = await asyncio.gather(
        client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]}),
        client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]}),
    )
    assert a.status_code == b.status_code == 200
    assert a.json()["refresh_token"] == b.json()["refresh_token"]


async def test_no_replay_once_signed_out(client: AsyncClient) -> None:
    first = await sign_in(client)
    second = (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).json()
    assert (await client.post("/v1/auth/sign-out", json={"refresh_token": second["refresh_token"]})).status_code == 204
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": first["refresh_token"]})).status_code == 401


async def test_sign_out_revokes_refresh(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 200
    assert (await client.post("/v1/auth/sign-out", json={"refresh_token": tokens["refresh_token"]})).status_code == 204
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})).status_code == 401
    # The access token ends with the sign-in, not 15 minutes later.
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 401
    # Sent again (the phone signed out offline and retries): still fine.
    assert (await client.post("/v1/auth/sign-out", json={"refresh_token": tokens["refresh_token"]})).status_code == 204


async def test_a_checked_sign_in_skips_the_database_for_a_minute(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    tokens = await sign_in(client)
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 200

    statements: list[str] = []

    def note(conn: object, cursor: object, statement: str, *rest: object) -> None:
        statements.append(statement)

    event.listen(engine.sync_engine, "before_cursor_execute", note)
    try:
        assert (await client.patch("/v1/me", json={"display_name": "Priya"}, headers=bearer(tokens))).status_code == 200
        # The person and their sign-in came from Redis: no reads of either table, only the rename's write.
        assert not [q for q in statements if "refresh_tokens" in q or ("FROM users" in q and "UPDATE" not in q)], statements
        assert any(q.startswith("UPDATE users") for q in statements)
    finally:
        event.remove(engine.sync_engine, "before_cursor_execute", note)
    # The rename cleared the cached row, so the next request reads the new name.
    assert (await client.get("/v1/me", headers=bearer(tokens))).json()["display_name"] == "Priya"
    assert (await client.get("/v1/me", headers=bearer(tokens))).json()["display_name"] == "Priya"

    # Redis down: every request checks the database instead.
    async def down(*args: object) -> None:
        raise RedisError("down")

    monkeypatch.setattr(sessions, "_usable", lambda: True)
    monkeypatch.setattr(sessions.redis(), "mget", down)
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 200


async def test_a_merged_away_account_is_signed_out_at_once(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios-client.apps.googleusercontent.com"])
    google = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="g-merge")
    theirs = (await client.post("/v1/auth/google", json={"id_token": google})).json()
    assert (await client.get("/v1/me", headers=bearer(theirs))).status_code == 200  # now cached
    mine = await sign_in(client, "other@example.com")
    again = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="g-merge")
    linked = await client.post("/v1/me/link/google", json={"id_token": again, "merge": True}, headers=bearer(mine))
    assert linked.status_code == 200, linked.text
    assert (await client.get("/v1/me", headers=bearer(theirs))).status_code == 401


async def test_sign_out_later_drops_the_push_token(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    device = "ab" * 32
    assert (await client.post("/v1/devices", json={"token": device, "environment": "sandbox"}, headers=bearer(tokens))).status_code < 300
    body = {"refresh_token": tokens["refresh_token"], "device_token": device}
    assert (await client.post("/v1/auth/sign-out", json=body)).status_code == 204
    async with SessionLocal() as session:
        assert await session.scalar(select(func.count()).select_from(Device)) == 0


async def test_sign_in_with_apple(client: AsyncClient) -> None:
    nonce = "a-random-nonce-1234567890"
    token = provider_token(identity.APPLE_ISSUER, "in.veyastudio.veyahealth", nonce=hashlib.sha256(nonce.encode()).hexdigest())
    response = await client.post("/v1/auth/apple", json={"identity_token": token, "nonce": nonce, "name": "Sid"})
    assert response.status_code == 200, response.text
    me = (await client.get("/v1/me", headers=bearer(response.json()))).json()
    assert me["providers"] == ["apple"]
    assert me["display_name"] == "Sid"


@pytest.mark.parametrize(
    ("iss", "aud", "nonce"),
    [
        ("https://evil.example.com", "in.veyastudio.veyahealth", None),
        ("https://appleid.apple.com", "com.someone.else", None),
        ("https://appleid.apple.com", "in.veyastudio.veyahealth", "wrong-nonce-0000000000"),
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


async def test_a_keys_outage_is_try_again_not_signed_out(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    class Unreachable:
        def get_signing_key_from_jwt(self, token: str) -> None:
            raise jwt.PyJWKClientConnectionError("Fail to fetch data from the url")

    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios-client.apps.googleusercontent.com"])
    token = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="1098")
    monkeypatch.setattr(identity, "_client", lambda url: Unreachable())
    response = await client.post("/v1/auth/google", json={"id_token": token})
    # Google's keys can't be fetched: the token may be fine. 503 with a wait, never 401 (which signs the app out).
    assert response.status_code == 503 and response.headers["retry-after"] == "5"
    assert "PyJWK" not in response.text and "url" not in response.text


async def test_two_first_sign_ins_at_once_make_one_account(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios-client.apps.googleusercontent.com"])
    token = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="2207")
    first, second = await asyncio.gather(
        client.post("/v1/auth/google", json={"id_token": token}), client.post("/v1/auth/google", json={"id_token": token})
    )
    assert first.status_code == second.status_code == 200, (first.text, second.text)
    assert first.json()["user_id"] == second.json()["user_id"]
    async with SessionLocal() as session:
        assert await session.scalar(select(func.count()).select_from(User)) == 1


async def test_delete_account_removes_everything(client: AsyncClient) -> None:
    tokens = await sign_in(client)
    change = {"kind": "symptom_note", "id": "n1", "updated_at": "2026-11-17T10:00:00Z", "payload": {"text": "Headache"}}
    await client.post("/v1/sync/push", json={"changes": [change]}, headers=bearer(tokens))
    assert (await client.delete("/v1/me", headers=bearer(tokens))).status_code == 204
    async with SessionLocal() as session:
        assert await session.get(User, uuid.UUID(tokens["user_id"])) is None
        assert await session.scalar(select(func.count()).select_from(Record)) == 0
    assert (await client.get("/v1/me", headers=bearer(tokens))).status_code == 401


async def test_google_checks_the_nonce(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    from app.config import get_settings

    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios-client.apps.googleusercontent.com"])
    token = provider_token("https://accounts.google.com", "ios-client.apps.googleusercontent.com", sub="1099", nonce="the-app-nonce")
    assert (await client.post("/v1/auth/google", json={"id_token": token, "nonce": "another-nonce"})).status_code == 401
    assert (await client.post("/v1/auth/google", json={"id_token": token, "nonce": "the-app-nonce"})).status_code == 200


async def test_merge_keeps_both_accounts_settings_and_names_the_merged_account(client: AsyncClient) -> None:
    kept, merged = await sign_in(client, "kept@example.com"), await sign_in(client, "merged@example.com")

    def setting(payload: dict) -> dict:
        return {"changes": [{"kind": "setting", "id": "me", "updated_at": "2026-12-01T10:00:00Z", "payload": payload}]}

    await client.post("/v1/sync/push", json=setting({"notify.sound": False, "diet": "kept"}), headers=bearer(kept))
    await client.post("/v1/sync/push", json=setting({"onboarding.done": True, "diet": "merged"}), headers=bearer(merged))
    profile = {"kind": "profile", "id": "me", "updated_at": "2026-12-01T10:00:00Z", "payload": {"profile.name": "Sid"}}
    await client.post("/v1/sync/push", json={"changes": [profile]}, headers=bearer(merged))
    async with SessionLocal() as session:
        into = await session.get_one(User, uuid.UUID(kept["user_id"]))
        await accounts.merge_accounts(session, into=into, from_id=uuid.UUID(merged["user_id"]))
        await session.commit()
    pulled = {c["kind"]: c["payload"] for c in (await client.get("/v1/sync/pull", headers=bearer(kept))).json()["changes"]}
    # Key by key: the kept account's keys stay, the other account's fill in the rest; its profile moves over.
    assert pulled["setting"] == {"notify.sound": False, "diet": "kept", "onboarding.done": True}
    assert pulled["profile"] == {"profile.name": "Sid"}
    # Signing in to the kept account names the merged one, so a phone still holding its changes keeps them.
    again = await sign_in(client, "kept@example.com")
    assert again["merged_ids"] == [merged["user_id"]]
    # The merged account's session is over.
    assert (await client.post("/v1/auth/refresh", json={"refresh_token": merged["refresh_token"]})).status_code == 401


async def test_sign_in_limit_counts_each_address_behind_the_proxy(client: AsyncClient) -> None:
    bad = {"identity_token": "x" * 40}
    for _ in range(30):
        await client.post("/v1/auth/apple", json=bad, headers={"X-Forwarded-For": "1.1.1.1, 10.0.0.1"})
    assert (await client.post("/v1/auth/apple", json=bad, headers={"X-Forwarded-For": "10.0.0.1"})).status_code == 429
    # Another person behind the same proxy isn't held up.
    assert (await client.post("/v1/auth/apple", json=bad, headers={"X-Forwarded-For": "10.0.0.2"})).status_code == 401
