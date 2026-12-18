"""Uploaded scans and PDFs (lab reports, prescriptions), read on the server.

A document of several pages is one row per page (each page is its own encrypted file), tied together by
`group_id`. The pages are read together, once they've all arrived (or a short wait has passed), and what was read
lives on the first page's row; the others are `stored`.
"""

import enum
import uuid
from datetime import date, datetime

from sqlalchemy import Date, DateTime, ForeignKey, Index, Integer, String, Text, UniqueConstraint, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps
from app.security.crypto import EncryptedJSON


class DocumentStatus(enum.StrEnum):
    processing = "processing"
    ready = "ready"
    failed = "failed"
    # Kept but not read on its own: a later page of a document read as one, or a document the phone already read.
    stored = "stored"


class Document(Timestamps, Base):
    __tablename__ = "documents"
    __table_args__ = (
        # One row per page the app sent, so an upload repeated after a lost reply returns the first one.
        UniqueConstraint("user_id", "client_id", name="uq_documents_user_id_client_id"),
        Index("ix_documents_user_id_group_id", "user_id", "group_id"),
    )

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    # The app's id for it, so the device can match it to its own copy.
    client_id: Mapped[str | None] = mapped_column(String(64))
    # The app's id for the whole document, shared by its pages ("<fileID>"), its place in it and how many there are.
    group_id: Mapped[str | None] = mapped_column(String(64))
    page_index: Mapped[int | None] = mapped_column(Integer)
    page_count: Mapped[int | None] = mapped_column(Integer)
    kind: Mapped[str] = mapped_column(String(20))  # lab_report | prescription
    status: Mapped[str] = mapped_column(String(20), default=DocumentStatus.processing)
    content_type: Mapped[str] = mapped_column(String(80))
    size_bytes: Mapped[int] = mapped_column(Integer)
    # SHA-256 of the file as uploaded, to spot the same file sent twice.
    content_hash: Mapped[str | None] = mapped_column(String(64))
    # Where the encrypted file sits in storage.
    storage_key: Mapped[str] = mapped_column(String(255))
    error: Mapped[str | None] = mapped_column(Text)
    # Read from the document: title, issuer, date, category, results or items, and notes on what wasn't read.
    extracted: Mapped[dict | None] = mapped_column(EncryptedJSON)
    document_date: Mapped[date | None] = mapped_column(Date)
    # A page the app rendered from a PDF comes with that page's own text ({"text": ...}), exact where OCR guesses.
    text_layer: Mapped[dict | None] = mapped_column(EncryptedJSON)
    pages: Mapped[int | None] = mapped_column(Integer)
    # When a worker started reading it (so two can't read it at once, and one that died can be spotted), and how
    # many times reading has started (the stuck-document sweep gives up after a few).
    reading_since: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    attempts: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
    # How many times it was read again for pages that arrived after it was read (`pipeline.reread`, at most two).
    rereads: Mapped[int] = mapped_column(Integer, default=0, server_default="0")
