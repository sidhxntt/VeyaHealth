"""People, how they sign in, and their refresh tokens."""

import uuid
from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, String, UniqueConstraint, Uuid
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base, Timestamps
from app.security.crypto import EncryptedJSON


class User(Timestamps, Base):
    __tablename__ = "users"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    email: Mapped[str | None] = mapped_column(String(320), index=True)
    display_name: Mapped[str | None] = mapped_column(String(120))
    last_seen_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))

    identities: Mapped[list["Identity"]] = relationship(back_populates="user", cascade="all, delete-orphan", passive_deletes=True)


class Identity(Timestamps, Base):
    """A sign-in method: Apple or Google (or `dev` locally), by its stable subject id."""

    __tablename__ = "identities"
    __table_args__ = (UniqueConstraint("provider", "subject", name="provider_subject"),)

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    provider: Mapped[str] = mapped_column(String(20))
    subject: Mapped[str] = mapped_column(String(255))
    email: Mapped[str | None] = mapped_column(String(320))
    # Sign in with Apple only: Apple's refresh token, swapped from the app's one-time code, kept (encrypted) only to
    # revoke the sign-in when the account is deleted (App Store rule 5.1.1(v)).
    apple_refresh_token: Mapped[str | None] = mapped_column(EncryptedJSON)

    user: Mapped[User] = relationship(back_populates="identities")


class RefreshToken(Timestamps, Base):
    """An opaque refresh token, stored only as a SHA-256 hash. Each use replaces
    it with a new one in the same family; reusing a replaced token revokes the
    whole family (a sign it was stolen)."""

    __tablename__ = "refresh_tokens"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    family_id: Mapped[uuid.UUID] = mapped_column(Uuid, index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    device_name: Mapped[str | None] = mapped_column(String(120))
    # The pair this token was swapped for (encrypted), kept for a short grace window after it's used: a reply lost
    # on the way back, or two requests refreshing at once, get the same new pair instead of ending the session.
    # Cleared once the window is over.
    replacement: Mapped[dict | None] = mapped_column(EncryptedJSON)


class AccountMerge(Timestamps, Base):
    """An account merged into another (`accounts.merge_accounts`). A phone still signed in to the merged-away
    account learns from this, when it signs in to the kept one, that its unsynced changes belong there too."""

    __tablename__ = "account_merges"

    merged_id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True)
    into_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
