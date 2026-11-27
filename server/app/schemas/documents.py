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


class DocumentOut(BaseModel):
    id: uuid.UUID
    client_id: str | None
    kind: str
    status: str
    content_type: str
    size_bytes: int
    pages: int | None
    error: str | None
    extracted: Extracted | None
    created_at: dt.datetime
    updated_at: dt.datetime
