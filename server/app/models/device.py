"""Phones registered for push: one row per APNs device token."""

import uuid

from sqlalchemy import CheckConstraint, ForeignKey, String, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps


class Device(Timestamps, Base):
    """An APNs token. It moves to whoever signed in on the phone last; Apple's dead tokens are deleted when a push
    comes back refused. `environment` is `sandbox` for simulator and Xcode builds, `production` for TestFlight and
    the App Store."""

    __tablename__ = "devices"
    # Only the two APNs hosts exist; the worker skips anything else, and the table refuses it.
    __table_args__ = (CheckConstraint("environment IN ('sandbox', 'production')", name="environment"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token: Mapped[str] = mapped_column(String(200), unique=True)
    environment: Mapped[str] = mapped_column(String(20), default="sandbox")
