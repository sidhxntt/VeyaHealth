"""Sync: devices push what changed and pull what others changed since their
cursor. The newest change (by the device's `updated_at`, stamped when the change
was made) wins; ties go to the one that reaches the server last. Deletions are
kept as tombstones so other devices learn about them.

- Each change is checked on its own: one the server can't take (a kind it doesn't
  know yet, a payload over 256 KB) is skipped and reported, and the rest of the
  batch syncs.
- A change stamped more than a few minutes ahead of the server's clock is clamped
  to now, so a phone with its clock set ahead can't win every conflict.
- The profile and the settings (`MERGED_KINDS`) merge key by key, each key with
  its own time, so two phones changing different fields both keep theirs, and a
  key an older app doesn't know survives its pushes.
- Everything except the profile and the settings is written in one statement per
  push (and the ones that lost to newer copies are read back in one more), so a
  first sync or a catch-up after a week offline is two round trips, not hundreds.
- Pushes for one person run one at a time (a transaction-scoped advisory lock), so
  sequence numbers are handed out in commit order and a pull can never move its
  cursor past a row that commits later.
- Many deletions at once that the app didn't mark as explicit (older apps worked
  deletions out from records being missing) are held back as `mass_delete`."""

import uuid
from datetime import UTC, datetime, timedelta
from typing import Any

from pydantic import ValidationError
from sqlalchemy import delete, func, select, text, tuple_
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models import Record
from app.models.record import RecordKind, record_seq
from app.schemas.sync import MAX_PAYLOAD_BYTES, Change, PullResponse, PushResponse, Rejected, ServerChange, Skipped

# Records that merge key by key instead of the newest whole record winning.
MERGED_KINDS = {RecordKind.profile.value, RecordKind.setting.value}


def _server_change(record: Record) -> ServerChange:
    return ServerChange(
        kind=record.kind,
        id=record.client_id,
        updated_at=record.client_updated_at,
        deleted=record.deleted,
        payload=None if record.deleted else record.payload,
        seq=record.seq,
    )


def lock_key(user_id: uuid.UUID) -> int:
    """A Postgres advisory lock id for one person (63 bits of their id)."""
    return user_id.int & ((1 << 63) - 1)


async def lock_user(session: AsyncSession, user_id: uuid.UUID) -> None:
    """Holds this person's sync lock until the transaction ends: their writes get sequence numbers in commit order."""
    await session.execute(text("SELECT pg_advisory_xact_lock(:key)"), {"key": lock_key(user_id)})


def _clamp(moment: datetime, now: datetime) -> datetime:
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=UTC)
    return now if moment > now + timedelta(seconds=get_settings().sync_future_skew_seconds) else moment


def _skip(raw: Any, error: ValidationError) -> Skipped:
    """Why one change couldn't be taken, in a fixed word the app can act on."""
    kind = str(raw.get("kind", ""))[:40] if isinstance(raw, dict) else ""
    record_id = str(raw.get("id", ""))[:64] if isinstance(raw, dict) else ""
    locations = {str(part) for issue in error.errors() for part in issue.get("loc", ())}
    if "kind" in locations and kind and kind not in {member.value for member in RecordKind}:
        return Skipped(kind=kind, id=record_id, reason="unknown_kind", message="This server doesn't know that kind of record yet")
    if "payload" in locations and any("256 KB" in str(issue.get("msg", "")) for issue in error.errors()):
        return Skipped(kind=kind, id=record_id, reason="too_large", message=f"Larger than {MAX_PAYLOAD_BYTES // 1024} KB")
    return Skipped(kind=kind, id=record_id, reason="invalid", message="The record couldn't be read")


async def _mass_delete(session: AsyncSession, user_id: uuid.UUID, deletions: list[Change], now: datetime) -> bool:
    """Would these deletions, with the last hour's, take more than the threshold and over half the account? Records
    already deleted don't count again (a push sent twice after its reply was lost)."""
    threshold = get_settings().sync_mass_delete_threshold
    if len(deletions) <= threshold // 4:
        return False
    keys = list({(change.kind.value, change.id) for change in deletions})
    already = await session.scalar(
        select(func.count())
        .select_from(Record)
        .where(Record.user_id == user_id, Record.deleted.is_(True), tuple_(Record.kind, Record.client_id).in_(keys))
    )
    fresh = len(keys) - (already or 0)
    since = now - timedelta(hours=1)
    recent, live = (
        await session.execute(
            select(
                func.count().filter(Record.deleted.is_(True), Record.updated_at > since),
                func.count().filter(Record.deleted.is_(False)),
            ).where(Record.user_id == user_id)
        )
    ).one()
    total = recent + fresh
    return total > threshold and total * 2 > live + recent


async def push(session: AsyncSession, user_id: uuid.UUID, raw_changes: list[Any], explicit_deletes: bool = False) -> PushResponse:
    now = datetime.now(UTC)
    accepted = 0
    rejected: list[Rejected] = []
    skipped: list[Skipped] = []
    changes: list[Change] = []
    for raw in raw_changes:
        try:
            changes.append(Change.model_validate(raw))
        except ValidationError as error:
            skipped.append(_skip(raw, error))
    await lock_user(session, user_id)

    deletions = [change for change in changes if change.deleted]
    if deletions and not explicit_deletes and await _mass_delete(session, user_id, deletions, now):
        for change in deletions:
            skipped.append(Skipped(kind=change.kind.value, id=change.id, reason="mass_delete", message="Too many deletions at once"))
        changes = [change for change in changes if not change.deleted]

    rows: dict[tuple[str, str], dict[str, Any]] = {}
    for change in changes:
        updated_at = _clamp(change.updated_at, now)
        if change.kind.value in MERGED_KINDS and not change.deleted:
            outcome = await _merge(session, user_id, change, updated_at, now)
            if outcome is None:
                accepted += 1
            else:
                rejected.append(outcome)
            continue
        key = (change.kind.value, change.id)
        held = rows.get(key)
        if held is not None:
            # The same record twice in one push (changed again while the first was waiting): one statement can't
            # write a row twice, so the newer is written and the other counts as taken, superseded either way.
            accepted += 1
            if held["client_updated_at"] > updated_at:
                continue
        rows[key] = {
            "id": uuid.uuid4(),
            "user_id": user_id,
            "kind": change.kind.value,
            "client_id": change.id,
            "client_updated_at": updated_at,
            "deleted": change.deleted,
            # Through the column type, so it's encrypted like any ORM write.
            "payload": None if change.deleted else change.payload,
        }
    if rows:
        written, lost = await _write(session, user_id, rows)
        accepted += written
        rejected += lost
    await session.commit()
    cursor = await session.scalar(select(Record.seq).where(Record.user_id == user_id).order_by(Record.seq.desc()).limit(1))
    return PushResponse(accepted=accepted, rejected=rejected, skipped=skipped, cursor=cursor or 0)


async def _write(session: AsyncSession, user_id: uuid.UUID, rows: dict[tuple[str, str], dict[str, Any]]) -> tuple[int, list[Rejected]]:
    """Writes whole records in one statement, each only if it's at least as new as the stored copy. Returns how many
    were written, and a rejection carrying the server's copy for each that lost to a newer one, in push order."""
    table = Record.__table__
    insert_statement = insert(table).values(list(rows.values()))
    statement = insert_statement.on_conflict_do_update(
        index_elements=[table.c.user_id, table.c.kind, table.c.client_id],
        set_={
            "client_updated_at": insert_statement.excluded.client_updated_at,
            "deleted": insert_statement.excluded.deleted,
            "payload": insert_statement.excluded.payload,
            "seq": record_seq.next_value(),
            "updated_at": insert_statement.excluded.updated_at,
        },
        # Only where this change is at least as new as what's stored.
        where=table.c.client_updated_at <= insert_statement.excluded.client_updated_at,
    ).returning(table.c.kind, table.c.client_id)
    written = {(kind, client_id) for kind, client_id in (await session.execute(statement)).all()}
    lost = [key for key in rows if key not in written]
    if not lost:
        return len(written), []
    current = {
        (record.kind, record.client_id): record
        for record in await session.scalars(
            select(Record).where(Record.user_id == user_id, tuple_(Record.kind, Record.client_id).in_(lost))
        )
    }
    rejected = [
        Rejected(
            kind=current[key].kind,
            id=current[key].client_id,
            reason="A newer version is on the server",
            current=_server_change(current[key]),
        )
        for key in lost
        if key in current
    ]
    return len(written), rejected


def stored_key_times(record: Record) -> dict[str, datetime]:
    """When each key of a merged record last changed. Keys from before per-key times count as the record's time."""
    raw = record.key_times or {}
    out: dict[str, datetime] = {}
    for key, value in raw.items():
        try:
            out[key] = datetime.fromisoformat(value)
        except (TypeError, ValueError):
            continue
    return out


def merge_payloads(
    stored: dict[str, Any] | None,
    stored_times: dict[str, datetime],
    stored_at: datetime | None,
    incoming: dict[str, Any],
    incoming_times: dict[str, datetime],
) -> tuple[dict[str, Any], dict[str, datetime], bool]:
    """Merges a pushed profile or settings payload into the stored one, key by key: a key is taken when its change
    is at least as new as the stored key's (a null value removes it). Keys the push doesn't mention stay. Returns
    the payload, the times, and whether any pushed key lost to a newer one. Pure, for the tests."""
    payload = dict(stored or {})
    times = dict(stored_times)
    lost = False
    for key, value in incoming.items():
        at = incoming_times[key]
        known = times.get(key, stored_at if key in payload else None)
        if known is not None and at < known:
            lost = True
            continue
        if value is None:
            payload.pop(key, None)
        else:
            payload[key] = value
        times[key] = at
    return payload, times, lost


async def _merge(session: AsyncSession, user_id: uuid.UUID, change: Change, updated_at: datetime, now: datetime) -> Rejected | None:
    """The profile or settings, merged key by key into what's stored. Returns a rejection carrying the merged copy
    when some of the pushed keys lost to newer ones, so the device takes it."""
    incoming = change.payload or {}
    key_times = {key: _clamp(at, now) for key, at in (change.key_times or {}).items()}
    incoming_times = {key: key_times.get(key, updated_at) for key in incoming}
    current = await session.scalar(
        select(Record).where(Record.user_id == user_id, Record.kind == change.kind.value, Record.client_id == change.id).with_for_update()
    )
    if current is None or current.deleted:
        stored, stored_times, stored_at = None, {}, None
        if current is not None and current.client_updated_at > updated_at:
            # Deleted after this change was made: the deletion stands.
            return Rejected(kind=change.kind, id=change.id, reason="A newer version is on the server", current=_server_change(current))
    else:
        stored, stored_times, stored_at = current.payload, stored_key_times(current), current.client_updated_at
    payload, times, lost = merge_payloads(stored, stored_times, stored_at, incoming, incoming_times)
    stamps = {key: at.isoformat() for key, at in times.items()}
    if current is None:
        current = Record(
            user_id=user_id, kind=change.kind.value, client_id=change.id, client_updated_at=updated_at, payload=payload, key_times=stamps
        )
        session.add(current)
    else:
        if payload != current.payload or current.deleted:
            current.payload = payload
            current.deleted = False
            current.seq = record_seq.next_value()
        current.key_times = stamps
        current.client_updated_at = max(current.client_updated_at, updated_at)
    await session.flush()
    if lost:
        await session.refresh(current)
        return Rejected(
            kind=change.kind, id=change.id, reason="Newer changes to some fields are on the server", current=_server_change(current)
        )
    return None


async def pull(session: AsyncSession, user_id: uuid.UUID, since: int, limit: int, kinds: list[str] | None) -> PullResponse:
    query = select(Record).where(Record.user_id == user_id, Record.seq > since)
    if kinds:
        query = query.where(Record.kind.in_(kinds))
    rows = (await session.scalars(query.order_by(Record.seq).limit(limit + 1))).all()
    has_more = len(rows) > limit
    rows = rows[:limit]
    return PullResponse(changes=[_server_change(row) for row in rows], cursor=rows[-1].seq if rows else since, has_more=has_more)


async def purge_tombstones(session: AsyncSession, older_than_days: int = 400) -> int:
    """Deletes tombstones older than `older_than_days`, so deleted records don't stay on the server forever. A phone
    that hasn't synced for longer than that keeps its own copy of a record deleted elsewhere meanwhile (rare, and
    nothing is lost). For a daily job (server-ops wires it into the worker's cron). Returns how many went."""
    cutoff = datetime.now(UTC) - timedelta(days=older_than_days)
    result = await session.execute(delete(Record).where(Record.deleted.is_(True), Record.updated_at < cutoff))
    await session.commit()
    return result.rowcount or 0
