"""Sync: devices push what changed and pull what others changed since their
cursor. The newest change (by the device's `updated_at`) wins; ties go to the
one that reaches the server last. Deletions are kept as tombstones so other
devices learn about them."""

import uuid

from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.models import Record
from app.models.record import record_seq
from app.schemas.sync import Change, PullResponse, PushResponse, Rejected, ServerChange


def _server_change(record: Record) -> ServerChange:
    return ServerChange(
        kind=record.kind,
        id=record.client_id,
        updated_at=record.client_updated_at,
        deleted=record.deleted,
        payload=None if record.deleted else record.payload,
        seq=record.seq,
    )


async def push(session: AsyncSession, user_id: uuid.UUID, changes: list[Change]) -> PushResponse:
    accepted = 0
    rejected: list[Rejected] = []
    table = Record.__table__
    for change in changes:
        values = {
            "id": uuid.uuid4(),
            "user_id": user_id,
            "kind": change.kind.value,
            "client_id": change.id,
            "client_updated_at": change.updated_at,
            "deleted": change.deleted,
            # Through the column type, so it's encrypted like any ORM write.
            "payload": None if change.deleted else change.payload,
        }
        insert_statement = insert(table).values(**values)
        statement = insert_statement.on_conflict_do_update(
            index_elements=[table.c.user_id, table.c.kind, table.c.client_id],
            set_={
                "client_updated_at": insert_statement.excluded.client_updated_at,
                "deleted": insert_statement.excluded.deleted,
                "payload": insert_statement.excluded.payload,
                "seq": record_seq.next_value(),
                "updated_at": insert_statement.excluded.updated_at,
            },
            # Only if this change is at least as new as what's stored.
            where=table.c.client_updated_at <= insert_statement.excluded.client_updated_at,
        ).returning(table.c.seq)
        written = (await session.execute(statement)).scalar_one_or_none()
        if written is None:
            current = await session.scalar(
                select(Record).where(Record.user_id == user_id, Record.kind == change.kind.value, Record.client_id == change.id)
            )
            if current is not None:
                rejected.append(
                    Rejected(kind=change.kind, id=change.id, reason="A newer version is on the server", current=_server_change(current))
                )
        else:
            accepted += 1
    await session.commit()
    cursor = await session.scalar(select(Record.seq).where(Record.user_id == user_id).order_by(Record.seq.desc()).limit(1))
    return PushResponse(accepted=accepted, rejected=rejected, cursor=cursor or 0)


async def pull(session: AsyncSession, user_id: uuid.UUID, since: int, limit: int, kinds: list[str] | None) -> PullResponse:
    query = select(Record).where(Record.user_id == user_id, Record.seq > since)
    if kinds:
        query = query.where(Record.kind.in_(kinds))
    rows = (await session.scalars(query.order_by(Record.seq).limit(limit + 1))).all()
    has_more = len(rows) > limit
    rows = rows[:limit]
    return PullResponse(changes=[_server_change(row) for row in rows], cursor=rows[-1].seq if rows else since, has_more=has_more)
