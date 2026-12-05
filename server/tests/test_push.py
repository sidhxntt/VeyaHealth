"""Push: registering phones, the test push, what APNs is sent, dead tokens, the app's switches, and the push when a
document has been read. APNs itself is faked with an httpx transport."""

import json
import uuid
from pathlib import Path

import httpx
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from httpx import AsyncClient
from sqlalchemy import select

from app.config import get_settings
from app.db import SessionLocal
from app.models import Device
from app.services import push
from tests.conftest import bearer, pushes, sign_in
from tests.test_documents import lab_image

TOKEN = "ab" * 32


async def register(client: AsyncClient, tokens: dict, token: str = TOKEN, environment: str = "sandbox") -> httpx.Response:
    return await client.post("/v1/devices", json={"token": token, "environment": environment}, headers=bearer(tokens))


async def test_register_moves_and_unregisters(client: AsyncClient, user: dict) -> None:
    assert (await register(client, user)).status_code == 201
    assert (await register(client, user, environment="production")).status_code == 201
    other = await sign_in(client, "rohan@example.com")
    assert (await register(client, other, token=TOKEN.upper())).status_code == 201
    async with SessionLocal() as session:
        devices = (await session.scalars(select(Device))).all()
    # One row: the token moved to whoever signed in on the phone last.
    assert len(devices) == 1
    assert devices[0].environment == "sandbox"
    assert (await client.delete(f"/v1/devices/{TOKEN}", headers=bearer(other))).status_code == 204
    async with SessionLocal() as session:
        assert (await session.scalars(select(Device))).all() == []


async def test_register_rejects_a_bad_token(client: AsyncClient, user: dict) -> None:
    assert (await register(client, user, token="not-a-token")).status_code == 422
    assert (await client.post("/v1/devices", json={"token": TOKEN})).status_code == 401


async def test_test_push_is_queued(client: AsyncClient, user: dict) -> None:
    await register(client, user)
    reply = await client.post("/v1/devices/test", headers=bearer(user))
    assert reply.status_code == 200
    assert reply.json()["devices"] == 1
    assert pushes[-1][1].kind == "test"


@pytest.fixture
def apns(monkeypatch: pytest.MonkeyPatch, tmp_path: Path) -> list[httpx.Request]:
    """Sets up a throwaway APNs key and an APNs that answers 200, except 410 for the token "dead…"."""
    key = ec.generate_private_key(ec.SECP256R1())
    path = tmp_path / "AuthKey_TEST.p8"
    path.write_bytes(key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()))
    monkeypatch.setattr(get_settings(), "apns_key_id", "TESTKEY123")
    monkeypatch.setattr(get_settings(), "apns_key_path", str(path))
    monkeypatch.setattr(push, "_token", push._Token())
    sent: list[httpx.Request] = []

    def answer(request: httpx.Request) -> httpx.Response:
        sent.append(request)
        if request.url.path.startswith("/3/device/dead"):
            return httpx.Response(410, json={"reason": "Unregistered"})
        return httpx.Response(200)

    transport = httpx.MockTransport(answer)
    monkeypatch.setattr(push, "_clients", {env: httpx.AsyncClient(base_url=url, transport=transport) for env, url in push.HOSTS.items()})
    return sent


async def _user_id(client: AsyncClient, tokens: dict) -> uuid.UUID:
    return uuid.UUID((await client.get("/v1/me", headers=bearer(tokens))).json()["id"])


async def test_send_reaches_apns_and_drops_dead_tokens(client: AsyncClient, user: dict, apns: list[httpx.Request]) -> None:
    await register(client, user, environment="production")
    await register(client, user, token="dead" + "0" * 60)
    message = push.Push(
        title="Your document is ready", body="Tap to see what was read.", kind="documents", route={"screen": "documents"}, collapse_id="d1"
    )
    async with SessionLocal() as session:
        result = await push.send(session, [await _user_id(client, user)], message)
    assert (result.sent, result.failed, result.removed) == (1, 1, 1)
    good = next(request for request in apns if TOKEN in request.url.path)
    assert good.url.host == "api.push.apple.com"
    assert good.headers["apns-topic"] == "in.veyastudio.veyahealth"
    assert good.headers["apns-collapse-id"] == "d1"
    assert good.headers["authorization"].startswith("bearer ")
    body = json.loads(good.content)
    assert body["aps"]["alert"] == {"title": "Your document is ready", "body": "Tap to see what was read."}
    assert body["route"] == {"screen": "documents"}
    async with SessionLocal() as session:
        assert [device.token for device in (await session.scalars(select(Device))).all()] == [TOKEN]


async def test_send_respects_the_apps_switch(client: AsyncClient, user: dict, apns: list[httpx.Request]) -> None:
    await register(client, user)
    change = {"kind": "setting", "id": "me", "updated_at": "2026-12-04T10:00:00Z", "deleted": False, "payload": {"notify.documents": False}}
    assert (await client.post("/v1/sync/push", json={"changes": [change]}, headers=bearer(user))).status_code == 200
    user_id = await _user_id(client, user)
    async with SessionLocal() as session:
        assert (await push.send(session, [user_id], push.Push(title="t", body="b", kind="documents"))).sent == 0
        assert (await push.send(session, [user_id], push.Push(title="t", body="b", kind="test"))).sent == 1


async def test_send_without_a_key_only_logs(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "apns_key_id", "")
    await register(client, user)
    async with SessionLocal() as session:
        result = await push.send(session, [await _user_id(client, user)], push.Push(title="t", body="b", kind="test"))
    assert (result.sent, result.failed) == (0, 0)


async def test_a_read_document_queues_one_push(client: AsyncClient, user: dict) -> None:
    for page in (0, 1):
        files = {"file": ("page.png", lab_image(), "image/png")}
        await client.post("/v1/documents", data={"kind": "lab_report", "client_id": f"file1-{page}"}, files=files, headers=bearer(user))
    documents = [message for _, message in pushes if message.kind == "documents"]
    assert len(documents) == 1
    assert documents[0].route == {"screen": "documents", "kind": "lab_report"}
    assert documents[0].collapse_id == "document-file1"
    # Nothing from the document is in it.
    assert documents[0].title in {"Your document is ready", "Couldn't read your document"}


async def test_an_unknown_environment_is_skipped(
    client: AsyncClient, user: dict, apns: list[httpx.Request], monkeypatch: pytest.MonkeyPatch
) -> None:
    # Registration refuses anything but sandbox and production (and so does the table); a row from before that, or
    # an APNs host we stop using, is skipped and logged, and everyone else still gets the push.
    assert (await register(client, user, environment="staging")).status_code == 422
    await register(client, user, environment="production")
    await register(client, user, token="cd" * 32, environment="sandbox")
    monkeypatch.setattr(push, "HOSTS", {"production": push.HOSTS["production"]})
    async with SessionLocal() as session:
        result = await push.send(session, [await _user_id(client, user)], push.Push(title="t", body="b", kind="test"))
    assert (result.sent, result.failed, result.skipped) == (1, 0, 1)


async def test_the_worker_skips_a_broken_push_job(client: AsyncClient, user: dict) -> None:
    from app import worker

    user_id = str(await _user_id(client, user))
    assert push.from_queue({"title": "t", "body": "b", "kind": "test", "extra": 1}) == push.Push(title="t", body="b", kind="test")
    for broken in ({"title": "t"}, "not a dict", {"title": "t", "body": "b", "kind": "test", "route": "x"}):
        result = await worker.send_push_job.__wrapped__({}, [user_id], broken)
        assert result["sent"] == 0 and result["skipped"] == 1
    result = await worker.send_push_job.__wrapped__({}, ["not-a-uuid"], {"title": "t", "body": "b", "kind": "test"})
    assert result == {"sent": 0, "failed": 0, "removed": 0, "skipped": 0}


async def test_the_key_can_be_a_variable_instead_of_a_file(
    client: AsyncClient, user: dict, apns: list[httpx.Request], monkeypatch: pytest.MonkeyPatch
) -> None:
    # Hosts that keep secrets as variables (Railway) have nowhere to put a .p8, so the key's own text is taken
    # instead, with the newlines written as \n.
    settings = get_settings()
    text = Path(settings.apns_key_path).read_text()
    monkeypatch.setattr(settings, "apns_key_path", "")
    monkeypatch.setattr(settings, "apns_key", text.replace("\n", "\\n"))
    monkeypatch.setattr(push, "_token", push._Token())
    assert push.configured()
    await register(client, user)
    async with SessionLocal() as session:
        result = await push.send(session, [await _user_id(client, user)], push.Push(title="t", body="b", kind="test"))
    assert (result.sent, result.failed) == (1, 0)
