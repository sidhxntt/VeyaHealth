"""The demo seed: what the app pulls when it signs in to the demo account."""

import json
from datetime import UTC, date, datetime, timedelta

from httpx import AsyncClient
from sqlalchemy import func, select

from app.db import SessionLocal
from app.models import Document, Record
from app.seed import metrics
from app.seed.__main__ import DATA, seed, shift, wipe
from tests.conftest import bearer

DEMO = json.loads(DATA.read_text())


async def _demo(client: AsyncClient) -> dict:
    response = await client.post("/v1/auth/dev", json={"email": DEMO["account"]["email"]})
    assert response.status_code == 200, response.text
    return response.json()


async def _pull_all(client: AsyncClient, tokens: dict) -> list[dict]:
    changes, since = [], 0
    while True:
        page = (await client.get(f"/v1/sync/pull?since={since}&limit=1000", headers=bearer(tokens))).json()
        changes += page["changes"]
        since = page["cursor"]
        if not page["has_more"]:
            return changes


def test_dates_move_by_whole_days() -> None:
    payload = {
        "day": "2026-11-12T18:30:00.000Z",
        "takenAt": None,
        "times": [540],
        "nested": [{"at": "2026-11-13T03:38:00.000Z"}],
        "text": "2026",
    }
    moved = shift(payload, 3)
    assert moved == {
        "day": "2026-11-15T18:30:00.000Z",
        "takenAt": None,
        "times": [540],
        "nested": [{"at": "2026-11-16T03:38:00.000Z"}],
        "text": "2026",
    }


def test_daily_numbers_match_the_app() -> None:
    # The values the app's old on-device generator gave for these dates.
    assert metrics.day_values(date(2026, 11, 17)) == {"sleep": 7.0, "steps": 9120.0, "restingHeartRate": 59.0}
    assert metrics.day_values(date(2025, 1, 1)) == {"sleep": 6.25, "steps": 6530.0, "restingHeartRate": 62.0}


async def test_seed_gives_the_demo_account_everything(client: AsyncClient) -> None:
    await seed(reset=False)
    tokens = await _demo(client)
    changes = await _pull_all(client, tokens)
    kinds: dict[str, int] = {}
    for change in changes:
        kinds[change["kind"]] = kinds.get(change["kind"], 0) + 1
    expected: dict[str, int] = {}
    for record in DEMO["records"]:
        expected[record["kind"]] = expected.get(record["kind"], 0) + 1
    for kind, count in expected.items():
        assert kinds[kind] == count, kind
    assert kinds["metric_day"] == metrics.DAYS_BACK + metrics.DAYS_AHEAD + 1
    assert kinds["metrics"] == 1

    # Dates moved from the file's anchor to today.
    days = (datetime.now(UTC).date() - date.fromisoformat(DEMO["anchor"])).days
    source = next(r for r in DEMO["records"] if r["kind"] == "symptom_note")
    pulled = next(c for c in changes if c["kind"] == "symptom_note" and c["id"] == source["id"])
    moved = datetime.fromisoformat(pulled["payload"]["createdAt"].replace("Z", "+00:00"))
    original = datetime.fromisoformat(source["payload"]["createdAt"].replace("Z", "+00:00"))
    assert moved - original == timedelta(days=days)

    # Every document with pages has its first page, drawn as a JPEG.
    documents = (await client.get("/v1/documents", headers=bearer(tokens))).json()
    with_pages = [r for r in DEMO["records"] if r["kind"] == "medical_document" and r["payload"]["pageCount"] > 0]
    assert {d["client_id"] for d in documents} == {f"{r['payload']['fileID']}-0" for r in with_pages}
    page = await client.get(f"/v1/documents/{documents[0]['id']}/file", headers=bearer(tokens))
    assert page.status_code == 200
    assert page.content[:2] == b"\xff\xd8"


async def test_seeding_again_keeps_edits(client: AsyncClient) -> None:
    await seed(reset=False)
    tokens = await _demo(client)
    note = next(r for r in DEMO["records"] if r["kind"] == "symptom_note")
    edited = {**note["payload"], "text": "Edited on the phone"}
    change = {"kind": "symptom_note", "id": note["id"], "updated_at": datetime.now(UTC).isoformat(), "payload": edited}
    assert (await client.post("/v1/sync/push", json={"changes": [change]}, headers=bearer(tokens))).json()["accepted"] == 1

    await seed(reset=False)
    changes = await _pull_all(client, tokens)
    assert next(c for c in changes if c["id"] == note["id"])["payload"]["text"] == "Edited on the phone"
    async with SessionLocal() as session:
        assert await session.scalar(select(func.count()).select_from(Document)) == len(
            [r for r in DEMO["records"] if r["kind"] == "medical_document" and r["payload"]["pageCount"] > 0]
        )


async def test_reset_puts_the_file_back_and_tombstones_the_rest(client: AsyncClient) -> None:
    await seed(reset=False)
    tokens = await _demo(client)
    extra = {"kind": "symptom_note", "id": "made-on-the-phone", "updated_at": datetime.now(UTC).isoformat(), "payload": {"text": "new"}}
    await client.post("/v1/sync/push", json={"changes": [extra]}, headers=bearer(tokens))

    await seed(reset=True)
    changes = {(c["kind"], c["id"]): c for c in await _pull_all(client, tokens)}
    assert changes[("symptom_note", "made-on-the-phone")]["deleted"] is True
    note = next(r for r in DEMO["records"] if r["kind"] == "symptom_note")
    assert changes[("symptom_note", note["id"])]["deleted"] is False
    async with SessionLocal() as session:
        live = await session.scalar(
            select(func.count()).select_from(Record).where(Record.deleted.is_(False), Record.kind == "symptom_note")
        )
    assert live == len([r for r in DEMO["records"] if r["kind"] == "symptom_note"])


async def test_wipe_empties_the_account_and_reset_refills_it(client: AsyncClient) -> None:
    await seed(reset=False)
    tokens = await _demo(client)

    await wipe()
    changes = await _pull_all(client, tokens)
    assert changes and all(c["deleted"] for c in changes)
    assert (await client.get("/v1/documents", headers=bearer(tokens))).json() == []

    await seed(reset=True)
    changes = await _pull_all(client, tokens)
    note = next(r for r in DEMO["records"] if r["kind"] == "symptom_note")
    assert next(c for c in changes if c["id"] == note["id"])["deleted"] is False
