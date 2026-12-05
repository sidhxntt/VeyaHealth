"""Synced records: everything the app keeps (notes, medicines, logs, goals,
cycle and men's logs, Mind, the profile), one row per item, with its payload
encrypted. The server orders changes with a global sequence (`seq`) so a
device can ask for "everything since cursor N"."""

import enum
import uuid
from datetime import datetime

from sqlalchemy import BigInteger, Boolean, DateTime, ForeignKey, Index, Sequence, String, UniqueConstraint, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps
from app.security.crypto import EncryptedJSON

record_seq = Sequence("record_seq", metadata=Base.metadata)


class RecordKind(enum.StrEnum):
    """Mirrors the app's SwiftData models (and the profile in UserDefaults)."""

    profile = "profile"
    symptom_note = "symptom_note"
    medical_document = "medical_document"
    medication = "medication"
    dose_log = "dose_log"
    personal_goal = "personal_goal"
    goal_log = "goal_log"
    personal_challenge = "personal_challenge"
    challenge_log = "challenge_log"
    workout_plan = "workout_plan"
    workout_log = "workout_log"
    score_snapshot = "score_snapshot"
    cycle_entry = "cycle_entry"
    mens_log = "mens_log"
    mind_log = "mind_log"
    # My Fitness: food eaten and weigh-ins.
    food_entry = "food_entry"
    weight_entry = "weight_entry"
    food_recipe = "food_recipe"
    setting = "setting"
    # Watch and Apple Health numbers: one record per date ("2026-11-17": sleep,
    # steps, resting heart rate) and one with today's detail (id "today"). Only the
    # demo seed writes them for now; HealthKit on the device will later.
    metric_day = "metric_day"
    metrics = "metrics"


class Record(Timestamps, Base):
    __tablename__ = "records"
    __table_args__ = (
        UniqueConstraint("user_id", "kind", "client_id", name="user_kind_client"),
        Index("ix_records_user_seq", "user_id", "seq"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"))
    kind: Mapped[str] = mapped_column(String(40))
    # The id the app gave it, stable across devices.
    client_id: Mapped[str] = mapped_column(String(64))
    # When the app last changed it: newer wins.
    client_updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    deleted: Mapped[bool] = mapped_column(Boolean, default=False)
    payload: Mapped[dict | None] = mapped_column(EncryptedJSON)
    # The profile and settings only: key → when it last changed (ISO 8601), so they merge key by key.
    key_times: Mapped[dict | None] = mapped_column(EncryptedJSON)
    seq: Mapped[int] = mapped_column(BigInteger, record_seq, server_default=record_seq.next_value())
