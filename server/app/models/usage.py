"""Care+ tokens per person per day (their own time zone), for the daily cap; and Idempotency-Key replies."""

import uuid
from datetime import date, datetime

from sqlalchemy import Date, DateTime, ForeignKey, Integer, LargeBinary, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps, utcnow


class AiUsage(Timestamps, Base):
    """Tokens one person used with Care+ (and reading their documents) on one day, in their own time zone. Rows go
    after 90 days. `reserved_tokens` is held by questions still being answered (`usage.over_cap`), so parallel
    questions can't all pass the cap; holds older than a few minutes no longer count (`reserved_at`)."""

    __tablename__ = "ai_usage"

    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    day: Mapped[date] = mapped_column(Date, primary_key=True)
    input_tokens: Mapped[int] = mapped_column(Integer, default=0)
    output_tokens: Mapped[int] = mapped_column(Integer, default=0)
    reserved_tokens: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    reserved_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))


class IdempotencyKey(Base):
    """The first reply to a write sent with `Idempotency-Key`, replayed for repeats for 24 hours. `status` 0 means
    the first request is still running. The body is the reply, which for some routes holds health data, so it's
    encrypted like everything else."""

    __tablename__ = "idempotency_keys"

    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), primary_key=True)
    key: Mapped[str] = mapped_column(String(200), primary_key=True)
    method: Mapped[str] = mapped_column(String(10))
    path: Mapped[str] = mapped_column(String(500))
    status: Mapped[int] = mapped_column(Integer, default=0)
    content_type: Mapped[str | None] = mapped_column(String(100))
    body: Mapped[bytes | None] = mapped_column(LargeBinary)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow, index=True)
