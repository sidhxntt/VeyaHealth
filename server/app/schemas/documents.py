import datetime as dt
import uuid

from pydantic import BaseModel, Field


class LabResult(BaseModel):
    test: str = Field(max_length=120)
    value: float
    unit: str = Field(default="", max_length=40)
    low: float | None = None
    high: float | None = None


class PrescribedItem(BaseModel):
    name: str = Field(max_length=120)
    strength: str | None = Field(default=None, max_length=60)
    dose: str | None = Field(default=None, max_length=120)
    frequency: str | None = Field(default=None, max_length=120)
    duration_days: int | None = None
    instructions: str | None = Field(default=None, max_length=240)


class Extracted(BaseModel):
    """What was read from a document, in the shape the app's MedicalDocument uses."""

    title: str | None = None
    issuer: str | None = None
    date: dt.date | None = None
    category: str = "general"
    results: list[LabResult] = Field(default_factory=list)
    items: list[PrescribedItem] = Field(default_factory=list)
    method: str = Field(default="rules", description="model or rules")
    # What wasn't read, said plainly ("Only the first 10 of 14 pages were read."), so nothing is cut off silently.
    notes: list[str] = Field(default_factory=list)
    # The same file was added before: the app's id for that document (its `group_id`, or its `client_id`).
    duplicate_of: str | None = None


class DocumentOut(BaseModel):
    id: uuid.UUID
    client_id: str | None
    group_id: str | None = None
    page_index: int | None = None
    page_count: int | None = None
    kind: str
    status: str
    content_type: str
    size_bytes: int
    pages: int | None
    error: str | None
    extracted: Extracted | None
    created_at: dt.datetime
    updated_at: dt.datetime
