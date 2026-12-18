"""What Care+ costs, per person per day: the daily cap, the hold each question takes while it's answered, adding each
answer's tokens, and carrying the count over when two accounts merge.

"Today" is the person's own day: the app sends its time zone (`X-Time-Zone: Europe/London`, read in `app.main`),
and requests without one (or with an unknown one) count on India time. A new time zone brings no fresh allowance:
tokens counted on another date since this one began count against it too (`_other_dates`).

The cap check and the count are one step: `over_cap` sets aside `CARE_HOLD_TOKENS` in the same statement that checks
the cap, so questions sent together each see the others' holds and can't all slip under it. `add` swaps the hold
for the real count. A hold that's never swapped (the request failed before the model was asked) stops counting
after a few minutes.
"""

import logging
import re
import uuid
from contextvars import ContextVar, Token
from dataclasses import dataclass
from datetime import UTC, date, datetime, time, timedelta
from functools import lru_cache
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from sqlalchemy import and_, case, delete, func, or_, select, text, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models import AiUsage
from app.observability import metrics
from app.services.llm import Meter

log = logging.getLogger(__name__)

INDIA = ZoneInfo("Asia/Kolkata")
# A hold older than this belongs to a request that ended without an answer: it no longer counts.
HOLD_LIFETIME = timedelta(minutes=10)
# A question in flight at midnight finishes on yesterday's row a little into today: that isn't another time zone.
DAY_CHANGE_MARGIN = HOLD_LIFETIME + timedelta(minutes=5)

_ZONE_NAME = re.compile(r"^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+){0,2}$")
_zone: ContextVar[ZoneInfo] = ContextVar("time_zone", default=INDIA)


@lru_cache(maxsize=512)
def zone(name: str | None) -> ZoneInfo:
    """The IANA time zone the app sent, or India when it's missing or not a real one."""
    if not name or len(name) > 64 or not _ZONE_NAME.match(name):
        return INDIA
    try:
        return ZoneInfo(name)
    except (ZoneInfoNotFoundError, ValueError, OSError):
        return INDIA


def use_zone(name: str | None) -> Token[ZoneInfo]:
    """Counts this request's day in `name` (the `X-Time-Zone` header). Undo with `reset_zone`."""
    return _zone.set(zone(name))


def reset_zone(token: Token[ZoneInfo]) -> None:
    _zone.reset(token)


def today() -> date:
    """Today where the person is: the day the cap counts against."""
    return datetime.now(_zone.get()).date()


@dataclass
class _Hold:
    user_id: uuid.UUID
    day: date
    tokens: int
    done: bool = False


# The hold this request took, swapped for the real count by `add`.
_hold: ContextVar[_Hold | None] = ContextVar("care_hold", default=None)


async def _other_dates(session: AsyncSession, user_id: uuid.UUID, day: date) -> int:
    """Tokens counted on another date that `day`'s cap counts too: a date still ahead of today in this request's
    time zone, or an earlier one written to since today began here. Someone who stays in one zone has neither. A
    request that names a new zone would otherwise get a fresh allowance (three dates exist at any moment)."""
    began = datetime.combine(day, time.min, tzinfo=_zone.get()) + DAY_CHANGE_MARGIN
    table = AiUsage.__table__
    total = await session.scalar(
        select(func.coalesce(func.sum(table.c.input_tokens + table.c.output_tokens), 0)).where(
            table.c.user_id == user_id,
            or_(table.c.day > day, and_(table.c.day < day, table.c.updated_at >= began)),
        )
    )
    return int(total or 0)


async def tokens_today(session: AsyncSession, user_id: uuid.UUID) -> int:
    day = today()
    row = await session.get(AiUsage, (user_id, day), populate_existing=True)
    return ((row.input_tokens + row.output_tokens) if row else 0) + await _other_dates(session, user_id, day)


async def over_cap(session: AsyncSession, user_id: uuid.UUID) -> bool:
    """True when this person has used today's tokens (with what other questions are holding). Otherwise holds
    `CARE_HOLD_TOKENS` for the question about to be answered, in the same statement, and returns False."""
    settings = get_settings()
    cap = settings.care_daily_tokens
    if cap <= 0:
        return True
    held = _hold.get()
    if held is not None and not held.done and held.user_id == user_id:
        # This request already holds its share: only the check.
        return await tokens_today(session, user_id) >= cap
    day = today()
    elsewhere = await _other_dates(session, user_id, day)
    if elsewhere >= cap:
        await session.rollback()
        return True
    tokens = max(settings.care_hold_tokens, 0)
    now = datetime.now(UTC)
    table = AiUsage.__table__
    live = case((table.c.reserved_at < now - HOLD_LIFETIME, 0), else_=table.c.reserved_tokens)
    statement = insert(table).values(user_id=user_id, day=day, input_tokens=0, output_tokens=0, reserved_tokens=tokens, reserved_at=now)
    statement = statement.on_conflict_do_update(
        index_elements=[table.c.user_id, table.c.day],
        set_={"reserved_tokens": live + tokens, "reserved_at": now, "updated_at": now},
        where=(table.c.input_tokens + table.c.output_tokens + live + elsewhere) < cap,
    ).returning(table.c.reserved_tokens)
    took = (await session.execute(statement)).scalar_one_or_none()
    await session.commit()
    if took is None:
        return True
    _hold.set(_Hold(user_id, day, tokens))
    return False


async def add(session: AsyncSession, user_id: uuid.UUID, meter: Meter, what: str) -> None:
    """Logs the tokens one answer (or one document) used and adds them to today's count, giving back the hold this
    request took. Never fails the caller."""
    log.info(
        "%s usage: %d input (%d from cache, %d cached), %d output tokens",
        what,
        meter.input,
        meter.cached,
        meter.written,
        meter.output,
        extra={"user_id": str(user_id)},
    )
    metrics.care_tokens.labels(direction="input").inc(meter.input)
    metrics.care_tokens.labels(direction="output").inc(meter.output)
    metrics.care_tokens.labels(direction="cache_read").inc(meter.cached)
    metrics.care_tokens.labels(direction="cache_write").inc(meter.written)
    held = _hold.get()
    release = held if held is not None and not held.done and held.user_id == user_id else None
    if release is not None:
        release.done = True
    if not meter.total and release is None:
        return
    table = AiUsage.__table__
    try:
        if release is not None:
            await session.execute(
                update(table)
                .where(table.c.user_id == user_id, table.c.day == release.day)
                .values(reserved_tokens=func.greatest(table.c.reserved_tokens - release.tokens, 0))
            )
        if meter.total:
            statement = insert(table).values(user_id=user_id, day=today(), input_tokens=meter.input, output_tokens=meter.output)
            statement = statement.on_conflict_do_update(
                index_elements=[table.c.user_id, table.c.day],
                set_={
                    "input_tokens": table.c.input_tokens + statement.excluded.input_tokens,
                    "output_tokens": table.c.output_tokens + statement.excluded.output_tokens,
                    "updated_at": datetime.now(UTC),
                },
            )
            await session.execute(statement)
        await session.commit()
    except Exception:
        await session.rollback()
        log.warning("could not save %s usage", what, exc_info=True)


async def merge_into(session: AsyncSession, into_id: uuid.UUID, from_id: uuid.UUID) -> None:
    """Account merge: adds `from_id`'s counts to `into_id`'s, day by day, then removes `from_id`'s rows, so merging
    two accounts can't reset today's cap. Runs in the caller's transaction (no commit)."""
    await session.execute(
        text(
            "INSERT INTO ai_usage (user_id, day, input_tokens, output_tokens, reserved_tokens, created_at, updated_at) "
            "SELECT :into, day, input_tokens, output_tokens, 0, now(), updated_at FROM ai_usage WHERE user_id = :other "
            "ON CONFLICT (user_id, day) DO UPDATE SET input_tokens = ai_usage.input_tokens + excluded.input_tokens, "
            # When each day's count was last written stays as it was: a merge isn't a use (see `_other_dates`).
            "output_tokens = ai_usage.output_tokens + excluded.output_tokens, "
            "updated_at = greatest(ai_usage.updated_at, excluded.updated_at)"
        ),
        {"into": into_id, "other": from_id},
    )
    await session.execute(delete(AiUsage).where(AiUsage.user_id == from_id))


async def usage_rows(session: AsyncSession, user_id: uuid.UUID) -> list[AiUsage]:
    return list((await session.scalars(select(AiUsage).where(AiUsage.user_id == user_id).order_by(AiUsage.day.desc()).limit(7))).all())
