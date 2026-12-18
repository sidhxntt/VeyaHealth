import asyncio
import uuid
from datetime import UTC, datetime, timedelta

from httpx import AsyncClient
from sqlalchemy import event, text

from app.db import SessionLocal, engine
from app.services import sync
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


async def test_a_big_push_is_two_statements(client: AsyncClient, user: dict) -> None:
    """A first sync or a week offline: hundreds of records in one push are written in one statement, and the ones
    that lost to newer copies are read back in one more, in the order they were pushed."""
    first = [change(f"n{i}", "2026-11-17T10:00:00Z", {"i": i}) for i in range(300)]
    assert (await client.post("/v1/sync/push", json={"changes": first}, headers=bearer(user))).json()["accepted"] == 300

    statements: list[str] = []

    def note(conn: object, cursor: object, statement: str, *rest: object) -> None:
        statements.append(statement)

    # Every tenth is older than the stored copy, and n1 comes twice (the second, newer one is kept).
    again = [change(f"n{i}", "2026-11-17T09:00:00Z" if i % 10 == 0 else "2026-11-17T11:00:00Z", {"i": -i}) for i in range(300)]
    again.append(change("n1", "2026-11-17T12:00:00Z", {"i": "latest"}))
    event.listen(engine.sync_engine, "before_cursor_execute", note)
    try:
        pushed = (await client.post("/v1/sync/push", json={"changes": again}, headers=bearer(user))).json()
    finally:
        event.remove(engine.sync_engine, "before_cursor_execute", note)
    records = [statement for statement in statements if "records" in statement]
    assert len(records) <= 3, records  # the upsert, the losers read back, the cursor
    assert pushed["accepted"] == 271
    assert [r["id"] for r in pushed["rejected"]] == [f"n{i}" for i in range(0, 300, 10)]
    assert all(r["current"]["payload"]["i"] == int(r["id"][1:]) for r in pushed["rejected"])

    pulled = (await client.get("/v1/sync/pull", params={"limit": 1000}, headers=bearer(user))).json()["changes"]
    payloads = {c["id"]: c["payload"]["i"] for c in pulled}
    assert payloads["n1"] == "latest" and payloads["n0"] == 0 and payloads["n2"] == -2
    assert len({c["seq"] for c in pulled}) == 300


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


async def test_skips_unknown_kinds_and_big_payloads_but_keeps_the_rest(client: AsyncClient, user: dict) -> None:
    changes = [
        change("x", "2026-11-17T10:00:00Z", {}, kind="nope"),
        change("big", "2026-11-17T10:00:00Z", {"blob": "a" * 300_000}),
        {"kind": "symptom_note", "id": "", "updated_at": "nonsense"},
        change("n1", "2026-11-17T10:00:00Z", {"text": "fine"}),
    ]
    reply = await client.post("/v1/sync/push", json={"changes": changes}, headers=bearer(user))
    assert reply.status_code == 200, reply.text
    body = reply.json()
    assert body["accepted"] == 1
    assert [(s["id"], s["reason"]) for s in body["skipped"]] == [("x", "unknown_kind"), ("big", "too_large"), ("", "invalid")]
    pulled = (await client.get("/v1/sync/pull", headers=bearer(user))).json()["changes"]
    assert [c["id"] for c in pulled] == ["n1"]


async def test_a_clock_set_ahead_cannot_win_every_conflict(client: AsyncClient, user: dict) -> None:
    future = (datetime.now(UTC) + timedelta(days=30)).isoformat()
    await client.post("/v1/sync/push", json={"changes": [change("n1", future, {"text": "from the fast phone"})]}, headers=bearer(user))
    stored = (await client.get("/v1/sync/pull", headers=bearer(user))).json()["changes"][0]
    assert datetime.fromisoformat(stored["updated_at"]) < datetime.now(UTC) + timedelta(minutes=1)
    # A real edit made a minute from now still wins.
    later = (datetime.now(UTC) + timedelta(minutes=1)).isoformat()
    reply = (
        await client.post("/v1/sync/push", json={"changes": [change("n1", later, {"text": "honest edit"})]}, headers=bearer(user))
    ).json()
    assert reply["accepted"] == 1


async def test_profile_and_settings_merge_key_by_key(client: AsyncClient, user: dict) -> None:
    def setting(at: str, payload: dict, key_times: dict | None = None) -> dict:
        return {**change("me", at, payload, kind="setting"), "key_times": key_times}

    await client.post(
        "/v1/sync/push",
        json={"changes": [setting("2026-11-17T10:00:00Z", {"a": 1, "b": 1, "newer.app.key": "kept"})]},
        headers=bearer(user),
    )
    # Phone 1 changes `a`, phone 2 changes `b` (made earlier, pushed later): both survive.
    one = await client.post("/v1/sync/push", json={"changes": [setting("2026-11-17T12:00:00Z", {"a": 2})]}, headers=bearer(user))
    assert one.json()["accepted"] == 1
    two = await client.post("/v1/sync/push", json={"changes": [setting("2026-11-17T11:00:00Z", {"b": 2})]}, headers=bearer(user))
    assert two.json()["accepted"] == 1
    # An older phone pushing its whole (stale) settings loses `a` but doesn't remove the key it doesn't know.
    stale = (
        await client.post(
            "/v1/sync/push",
            json={"changes": [setting("2026-11-17T11:30:00Z", {"a": 0, "c": 3}, {"a": "2026-11-17T09:00:00Z"})]},
            headers=bearer(user),
        )
    ).json()
    assert stale["accepted"] == 0
    assert stale["rejected"][0]["current"]["payload"] == {"a": 2, "b": 2, "c": 3, "newer.app.key": "kept"}
    # A null removes a key.
    await client.post("/v1/sync/push", json={"changes": [setting("2026-11-17T13:00:00Z", {"c": None})]}, headers=bearer(user))
    pulled = (await client.get("/v1/sync/pull", params={"kind": "setting"}, headers=bearer(user))).json()["changes"]
    assert pulled[0]["payload"] == {"a": 2, "b": 2, "newer.app.key": "kept"}


def test_merge_payloads_is_pure() -> None:
    t = datetime(2026, 11, 17, 10, tzinfo=UTC)
    payload, times, lost = sync.merge_payloads({"a": 1}, {}, t, {"a": 2, "b": 3}, {"a": t - timedelta(hours=1), "b": t})
    assert payload == {"a": 1, "b": 3} and lost is True and times == {"b": t}


async def test_mass_deletes_need_the_apps_say_so(client: AsyncClient, user: dict) -> None:
    notes = [change(f"n{i}", "2026-11-17T10:00:00Z", {"i": i}) for i in range(300)]
    await client.post("/v1/sync/push", json={"changes": notes}, headers=bearer(user))
    wipe = [change(f"n{i}", "2026-11-17T11:00:00Z", deleted=True) for i in range(300)]
    held = (await client.post("/v1/sync/push", json={"changes": wipe}, headers=bearer(user))).json()
    assert held["accepted"] == 0 and {s["reason"] for s in held["skipped"]} == {"mass_delete"}
    # A few deletions go through as usual.
    few = (await client.post("/v1/sync/push", json={"changes": wipe[:3]}, headers=bearer(user))).json()
    assert few["accepted"] == 3
    # "Delete all my data" says so.
    meant = (await client.post("/v1/sync/push", json={"changes": wipe, "explicit_deletes": True}, headers=bearer(user))).json()
    assert meant["skipped"] == [] and meant["accepted"] == 300


async def test_deletions_sent_twice_are_not_held_back(client: AsyncClient, user: dict) -> None:
    """The reply to a push of deletions was lost and the app sends it again: those records are already deleted, so
    they don't count twice towards "too many deletions at once"."""
    notes = [change(f"n{i}", "2026-11-17T10:00:00Z", {"i": i}) for i in range(300)]
    await client.post("/v1/sync/push", json={"changes": notes}, headers=bearer(user))
    some = [change(f"n{i}", "2026-11-17T11:00:00Z", deleted=True) for i in range(120)]
    first = (await client.post("/v1/sync/push", json={"changes": some}, headers=bearer(user))).json()
    again = (await client.post("/v1/sync/push", json={"changes": some}, headers=bearer(user))).json()
    assert first["accepted"] == again["accepted"] == 120 and again["skipped"] == []


async def test_a_late_commit_is_never_skipped(client: AsyncClient, user: dict) -> None:
    """Two pushes for one person at once: the second waits for the first, so its rows can't get lower sequence
    numbers that commit later than rows a pull already moved past."""
    first = (await client.post("/v1/sync/push", json={"changes": [change("a", "2026-11-17T10:00:00Z", {})]}, headers=bearer(user))).json()
    async with SessionLocal() as slow:
        # A push that has taken the lock and a sequence number but hasn't committed.
        await sync.lock_user(slow, uuid.UUID(user["user_id"]))
        await slow.execute(text("SELECT nextval('record_seq')"))
        racing = asyncio.create_task(
            client.post("/v1/sync/push", json={"changes": [change("b", "2026-11-17T10:00:00Z", {})]}, headers=bearer(user))
        )
        await asyncio.sleep(0.3)
        assert not racing.done()
        await slow.rollback()
    await racing
    pulled = (await client.get("/v1/sync/pull", params={"since": first["cursor"]}, headers=bearer(user))).json()
    assert [c["id"] for c in pulled["changes"]] == ["b"]


async def test_tombstones_are_purged_after_a_long_while(client: AsyncClient, user: dict) -> None:
    await client.post("/v1/sync/push", json={"changes": [change("n1", "2026-11-17T10:00:00Z", deleted=True)]}, headers=bearer(user))
    async with engine.begin() as connection:
        await connection.execute(text("update records set updated_at = now() - interval '500 days'"))
    async with SessionLocal() as session:
        assert await sync.purge_tombstones(session) == 1


async def test_the_size_limit_counts_bytes_as_stored(client: AsyncClient, user: dict) -> None:
    # 60,000 Devanagari letters are 180 KB as UTF-8. Counted as "\\uXXXX" escapes they'd be 360 KB, and refused.
    hindi = change("n-hi", "2026-11-17T10:00:00Z", {"text": "क" * 60_000})
    pushed = (await client.post("/v1/sync/push", json={"changes": [hindi]}, headers=bearer(user))).json()
    assert pushed["skipped"] == [] and pushed["accepted"] == 1
    # 100,000 of them are 300 KB: over the limit however they're counted, so skipped and reported.
    big = change("n-big", "2026-11-17T10:00:00Z", {"text": "क" * 100_000})
    pushed = (await client.post("/v1/sync/push", json={"changes": [big]}, headers=bearer(user))).json()
    assert pushed["accepted"] == 0 and [s["id"] for s in pushed["skipped"]] == ["n-big"]
