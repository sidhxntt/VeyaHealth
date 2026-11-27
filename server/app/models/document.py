"""Uploaded scans and PDFs (lab reports, prescriptions), read on the server."""

import enum
import uuid
from datetime import date

from sqlalchemy import Date, ForeignKey, Integer, String, Text, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps
from app.security.crypto import EncryptedJSON


class DocumentStatus(enum.StrEnum):
    processing = "processing"
    ready = "ready"
    failed = "failed"


class Document(Timestamps, Base):
    __tablename__ = "documents"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    # The app's id for it, so the device can match it to its own copy.
    client_id: Mapped[str | None] = mapped_column(String(64))
    kind: Mapped[str] = mapped_column(String(20))  # lab_report | prescription
    status: Mapped[str] = mapped_column(String(20), default=DocumentStatus.processing)
    content_type: Mapped[str] = mapped_column(String(80))
    size_bytes: Mapped[int] = mapped_column(Integer)
    # Where the encrypted file sits in storage.
    storage_key: Mapped[str] = mapped_column(String(255))
    error: Mapped[str | None] = mapped_column(Text)
    # Read from the document: title, issuer, date, category, results or items.
    extracted: Mapped[dict | None] = mapped_column(EncryptedJSON)
    document_date: Mapped[date | None] = mapped_column(Date)
    pages: Mapped[int | None] = mapped_column(Integer)
