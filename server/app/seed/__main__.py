"""`python -m app.seed [--reset]`, `python -m app.seed export` and `python -m app.seed wipe`. See __init__.py."""

import asyncio
import json
import re
import sys
import uuid
from datetime import UTC, date, datetime
from pathlib import Path
from typing import Any

from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.db import SessionLocal, engine
from app.models import Document, DocumentStatus, Identity, Record, User
from app.models.record import record_seq
from app.seed import days as day_keys
from app.seed import fitness, metrics, pages
from app.services import storage

DATA = Path(__file__).with_name("demo.json")
# The dates the app writes: "2026-11-15T18:30:00.000Z".
ISO = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$")
# Kinds the seed works out itself rather than reading from demo.json. (My Fitness's generated records are
# told apart by their ids: see `fitness.py`.)
GENERATED = {"metric_day", "metrics"}


def _parse(text: str) -> datetime:
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def shift(value: Any, days: int) -> Any:
    """Every date in a payload, `days` later: day keys by whole UTC days, moments by whole days on the person's
    clock, so a time stays the same time across a daylight-saving change (see days.py)."""
    return day_keys.shift(value, days, ISO)


async def _account(session: AsyncSession, email: str, name: str | None) -> User:
    """The demo user, made the way /v1/auth/dev makes one if it isn't there yet."""
    found = await session.scalar(select(Identity).where(Identity.provider == "dev", Identity.subject == email))
    if found is not None:
        return await session.get_one(User, found.user_id)
    user = User(email=email, display_name=name)
    session.add(user)
    await session.flush()
    session.add(Identity(user_id=user.id, provider="dev", subject=email, email=email))
    return user


async def _upsert(session: AsyncSession, user_id: uuid.UUID, kind: str, client_id: str, payload: dict | None, *, replace: bool) -> bool:
    """Writes one record. Without `replace`, one that's already there is left alone."""
    table = Record.__table__
    now = datetime.now(UTC)
    statement = insert(table).values(
        id=uuid.uuid4(),
        user_id=user_id,
        kind=kind,
        client_id=client_id,
        client_updated_at=now,
        deleted=payload is None,
        payload=payload,
        created_at=now,
        updated_at=now,
    )
    if replace:
        statement = statement.on_conflict_do_update(
            index_elements=[table.c.user_id, table.c.kind, table.c.client_id],
            set_={
                "client_updated_at": now,
                "deleted": payload is None,
                "payload": statement.excluded.payload,
                # The seed's values are the newest: per-key times from earlier pushes would outrank them.
                "key_times": None,
                "seq": record_seq.next_value(),
                "updated_at": now,
            },
        )
    else:
        statement = statement.on_conflict_do_nothing(index_elements=[table.c.user_id, table.c.kind, table.c.client_id])
    result = await session.execute(statement.returning(table.c.id))
    return result.scalar_one_or_none() is not None


async def _fill_in(session: AsyncSession, user_id: uuid.UUID, kind: str, client_id: str, payload: dict) -> int:
    """Keys of `payload` the stored record lacks, or holds blank, are added; what's there stays. A tombstone counts as
    missing."""
    current = await session.scalar(
        select(Record).where(Record.user_id == user_id, Record.kind == kind, Record.client_id == client_id, Record.deleted.is_(False))
    )
    before = (current.payload or {}) if current is not None else {}
    after = {**payload, **{key: value for key, value in before.items() if value not in ("", None)}}
    if current is not None and after == before:
        return 0
    return int(await _upsert(session, user_id, kind, client_id, after, replace=True))


async def _page(session: AsyncSession, user_id: uuid.UUID, record: dict, patient: str) -> None:
    """The document's first page, stored like an upload named "<fileID>-0"."""
    payload = record["payload"]
    client_id = f"{payload['fileID']}-0"
    if await session.scalar(select(Document.id).where(Document.user_id == user_id, Document.client_id == client_id)):
        return
    data = pages.render(payload["kindID"], payload["extractedText"], patient, _parse(payload["createdAt"]))
    document_id = uuid.uuid4()
    key = storage.new_key(user_id, document_id)
    await storage.save(key, data)
    lines = payload["extractedText"].split("\n")
    session.add(
        Document(
            id=document_id,
            user_id=user_id,
            client_id=client_id,
            kind="prescription" if payload["kindID"] == "prescription" else "lab_report",
            status=DocumentStatus.ready,
            content_type="image/jpeg",
            size_bytes=len(data),
            storage_key=key,
            extracted={"title": payload["title"], "issuer": lines[0] if lines else None, "method": "rules"},
            pages=1,
        )
    )


async def _clear(session: AsyncSession, user_id: uuid.UUID) -> int:
    """Every record becomes a tombstone, so devices that had them drop them on their next pull. Pages go too."""
    rows = (await session.scalars(select(Record).where(Record.user_id == user_id, Record.deleted.is_(False)))).all()
    for record in rows:
        await _upsert(session, user_id, record.kind, record.client_id, None, replace=True)
    for document in (await session.scalars(select(Document).where(Document.user_id == user_id))).all():
        await storage.delete(document.storage_key)
        await session.delete(document)
    return len(rows)


async def seed(reset: bool) -> None:
    data = json.loads(DATA.read_text())
    today = datetime.now(UTC).date()
    days = (today - date.fromisoformat(data["anchor"])).days
    account = data["account"]
    async with SessionLocal() as session:
        user = await _account(session, account["email"], account.get("name"))
        if reset:
            await _clear(session, user.id)

        # Day stamps as day keys (an older export holds local midnights), then moved to today.
        records = [{**record, "payload": shift(day_keys.normalize(record["kind"], record["payload"]), days)} for record in data["records"]]
        added = 0
        for record in records:
            added += await _upsert(session, user.id, record["kind"], record["id"], record["payload"], replace=reset)
        if not reset:
            # The profile and settings keys the account is missing (or has blank) are filled in from the file, so an
            # account that signed in and skipped through onboarding before it was seeded still opens as the demo.
            for record in records:
                if record["kind"] in ("profile", "setting"):
                    added += await _fill_in(session, user.id, record["kind"], record["id"], record["payload"])

        patient = next((r["payload"].get("profile.name") for r in records if r["kind"] == "profile"), None) or account.get("name") or ""
        for record in records:
            if record["kind"] == "medical_document" and record["payload"].get("pageCount", 0) > 0:
                await _page(session, user.id, record, patient)

        # My Fitness: food, weigh-ins, workouts, fitness goals and challenges, and My Fitness on in the profile.
        added += await _fitness(session, user.id, replace=reset)

        # Watch numbers: every day in the window, and today's detail.
        for day in metrics.days_around(today):
            added += await _upsert(session, user.id, "metric_day", day.isoformat(), metrics.day_values(day), replace=reset)
        added += await _upsert(session, user.id, "metrics", "today", metrics.today_detail(today), replace=True)
        await session.commit()
    print(f"Seeded {account['email']}: {added} records written ({'reset' if reset else 'missing ones only'}), dates moved {days} days.")


async def _fitness(session: AsyncSession, user_id: uuid.UUID, *, replace: bool) -> int:
    """My Fitness's generated records, then the profile and settings with My Fitness filled in where they're
    missing (what's already there is kept)."""
    today = fitness.today()
    added = 0
    for kind, client_id, payload in fitness.records(today):
        added += await _upsert(session, user_id, kind, client_id, payload, replace=replace)
    for kind, merge in (("profile", fitness.profile), ("setting", fitness.settings)):
        current = await session.scalar(
            select(Record).where(Record.user_id == user_id, Record.kind == kind, Record.client_id == "me", Record.deleted.is_(False))
        )
        before = current.payload if current is not None else None
        after = merge(before, today)
        if after != before:
            added += await _upsert(session, user_id, kind, "me", after, replace=True)
    return added


async def seed_fitness() -> None:
    """Writes (or rewrites) only My Fitness's generated records and fills in the profile and settings, leaving
    everything else in the account as it is. `make seed-fitness`."""
    email = json.loads(DATA.read_text())["account"]["email"]
    async with SessionLocal() as session:
        identity = await session.scalar(select(Identity).where(Identity.provider == "dev", Identity.subject == email))
        if identity is None:
            sys.exit(f"No {email} account. Run `make up` (or sign in from the app) first.")
        written = await _fitness(session, identity.user_id, replace=True)
        await session.commit()
    print(f"Seeded My Fitness for {email}: {written} records written.")


async def wipe() -> None:
    """Empties the demo account but keeps the user. `seed --reset` (`make seed`) brings everything back."""
    email = json.loads(DATA.read_text())["account"]["email"]
    async with SessionLocal() as session:
        identity = await session.scalar(select(Identity).where(Identity.provider == "dev", Identity.subject == email))
        if identity is None:
            sys.exit(f"No {email} account.")
        removed = await _clear(session, identity.user_id)
        await session.commit()
    print(f"Wiped {email}: {removed} records removed.")


async def export() -> None:
    """The demo account's records as they are now, dated from today. Watch numbers are left out (the seed makes them)."""
    data = json.loads(DATA.read_text()) if DATA.exists() else {"account": {"email": "demo@veyahealth.app", "name": "Sid"}}
    email = data["account"]["email"]
    async with SessionLocal() as session:
        identity = await session.scalar(select(Identity).where(Identity.provider == "dev", Identity.subject == email))
        if identity is None:
            sys.exit(f"No {email} account. Sign in from the app first.")
        rows = (
            await session.scalars(
                select(Record)
                .where(Record.user_id == identity.user_id, Record.deleted.is_(False), Record.kind.not_in(GENERATED))
                .order_by(Record.kind, Record.client_id)
            )
        ).all()
    # My Fitness's generated records are made again by the seed: leave them out too.
    generated = fitness.ids(fitness.today())
    rows = [row for row in rows if row.client_id not in generated]
    data["anchor"] = datetime.now(UTC).date().isoformat()
    data["records"] = [{"kind": row.kind, "id": row.client_id, "payload": row.payload} for row in rows]
    DATA.write_text(json.dumps(data, indent=1, ensure_ascii=False, sort_keys=True) + "\n")
    print(f"Wrote {len(rows)} records to {DATA}.")


async def main() -> None:
    if not get_settings().is_dev:
        sys.exit("The demo seed is for development only.")
    try:
        if sys.argv[1:2] == ["export"]:
            await export()
        elif sys.argv[1:2] == ["fitness"]:
            await seed_fitness()
        elif sys.argv[1:2] == ["wipe"]:
            await wipe()
        else:
            await seed(reset="--reset" in sys.argv[1:])
    finally:
        await engine.dispose()


if __name__ == "__main__":
    asyncio.run(main())
