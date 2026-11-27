from httpx import AsyncClient
from sqlalchemy import text

from app.db import engine
from tests.conftest import bearer, sign_in


def change(id: str, at: str, payload: dict | None = None, kind: str = "symptom_note", deleted: bool = False) -> dict:
    return {"kind": kind, "id": id, "updated_at": at, "deleted": deleted, "payload": payload}


async def test_push_then_pull(client: AsyncClient, user: dict) -> None:
    changes = [
        change("n1", "2026-11-17T10:00:00Z", {"text": "Headache", "category": "head"}),
        change("m1", "2026-11-17T10:00:00Z", {"name": "Metformin"}, kind="medication"),
    ]
    pushed = (await client.post("/v1/sync/push", json={"changes": changes}, headers=bearer(user))).json()
    assert pushed["accepted"] == 2 and pushed["rejected"] == []
    pulled = (await client.get("/v1/sync/pull", params={"since": 0}, headers=bearer(user))).json()
    assert {c["id"] for c in pulled["changes"]} == {"n1", "m1"}
    assert pulled["cursor"] == pushed["cursor"]
    assert next(c for c in pulled["changes"] if c["id"] == "n1")["payload"]["text"] == "Headache"
    # Nothing new since the cursor.
    assert (await client.get("/v1/sync/pull", params={"since": pulled["cursor"]}, headers=bearer(user))).json()["changes"] == []


async def test_newer_change_wins(client: AsyncClient, user: dict) -> None:
    await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T10:00:00Z", {"text": "v2"})]}, headers=bearer(user))
    stale = (
        await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T09:00:00Z", {"text": "v1"})]}, headers=bearer(user))
    ).json()
    assert stale["accepted"] == 0
    assert stale["rejected"][0]["current"]["payload"]["text"] == "v2"
    newer = (
        await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T11:00:00Z", {"text": "v3"})]}, headers=bearer(user))
    ).json()
    assert newer["accepted"] == 1
    pulled = (await client.get("/v1/sync/pull", headers=bearer(user))).json()["changes"]
    assert len(pulled) == 1 and pulled[0]["payload"]["text"] == "v3"


async def test_deletion_is_a_tombstone(client: AsyncClient, user: dict) -> None:
    first = (
        await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T10:00:00Z", {"text": "x"})]}, headers=bearer(user))
    ).json()
    await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T12:00:00Z", deleted=True)]}, headers=bearer(user))
    pulled = (await client.get("/v1/sync/pull", params={"since": first["cursor"]}, headers=bearer(user))).json()["changes"]
    assert pulled == [{**pulled[0], "deleted": True, "payload": None}]


async def test_paging_and_kind_filter(client: AsyncClient, user: dict) -> None:
    changes = [change(f"d{i}", "2026-11-17T10:00:00Z", {"i": i}, kind="dose_log") for i in range(7)] + [
        change("c1", "2026-11-17T10:00:00Z", {"flow": "light"}, kind="cycle_entry")
    ]
    await client.post("/v1/sync/push", json={"changes": changes}, headers=bearer(user))
    page = (await client.get("/v1/sync/pull", params={"limit": 5}, headers=bearer(user))).json()
    assert len(page["changes"]) == 5 and page["has_more"] is True
    rest = (await client.get("/v1/sync/pull", params={"since": page["cursor"], "limit": 5}, headers=bearer(user))).json()
    assert len(rest["changes"]) == 3 and rest["has_more"] is False
    only = (await client.get("/v1/sync/pull", params={"kind": "cycle_entry"}, headers=bearer(user))).json()
    assert [c["id"] for c in only["changes"]] == ["c1"]


async def test_people_only_see_their_own(client: AsyncClient, user: dict) -> None:
    await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T10:00:00Z", {"text": "mine"})]}, headers=bearer(user))
    other = await sign_in(client, "someone@example.com")
    assert (await client.get("/v1/sync/pull", headers=bearer(other))).json()["changes"] == []
    # Same client id, different person: a separate record.
    assert (
        await client.post(
            "/v1/sync/push", json={"changes": [change("n1", "2026-11-17T09:00:00Z", {"text": "theirs"})]}, headers=bearer(other)
        )
    ).json()["accepted"] == 1


async def test_payloads_are_encrypted_at_rest(client: AsyncClient, user: dict) -> None:
    await client.post(
        "/v1/sync/push", json={"changes": [change("n1", "2026-11-17T10:00:00Z", {"text": "Very private headache"})]}, headers=bearer(user)
    )
    async with engine.connect() as connection:
        raw = (await connection.execute(text("select payload from records"))).scalar_one()
    assert b"private" not in bytes(raw)


async def test_rejects_unknown_kinds_and_big_payloads(client: AsyncClient, user: dict) -> None:
    bad = await client.post("/v1/sync/push", json={"changes": [change("x", "2026-11-17T10:00:00Z", {}, kind="nope")]}, headers=bearer(user))
    assert bad.status_code == 422
    big = await client.post(
        "/v1/sync/push", json={"changes": [change("x", "2026-11-17T10:00:00Z", {"blob": "a" * 300_000})]}, headers=bearer(user)
    )
    assert big.status_code == 422
