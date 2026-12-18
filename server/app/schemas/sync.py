from datetime import datetime
from typing import Any

from pydantic import BaseModel, Field, field_validator

from app.models.record import RecordKind

MAX_PAYLOAD_BYTES = 256 * 1024


class Change(BaseModel):
    """One record as the device has it. `deleted` changes carry no payload."""

    kind: RecordKind
    id: str = Field(min_length=1, max_length=64, description="The app's stable id for the record")
    updated_at: datetime = Field(description="When the device last changed it (newer wins)")
    deleted: bool = False
    payload: dict[str, Any] | None = None
    # The profile and settings only: when each key in `payload` changed (missing keys use `updated_at`). They merge
    # key by key; a null value removes the key.
    key_times: dict[str, datetime] | None = None

    @field_validator("payload")
    @classmethod
    def _size(cls, value: dict[str, Any] | None) -> dict[str, Any] | None:
        import json

        # In UTF-8 bytes: escaped, every Hindi or Tamil letter would count six times.
        if value is not None and len(json.dumps(value, separators=(",", ":"), ensure_ascii=False).encode()) > MAX_PAYLOAD_BYTES:
            raise ValueError("payload is larger than 256 KB")
        return value


class PushRequest(BaseModel):
    # Each one is checked on its own (see `Change`): one the server can't take is skipped and reported in
    # `skipped`, and the rest still sync.
    changes: list[dict[str, Any]] = Field(max_length=500, description="Changes, each shaped like `Change`")
    # The app recorded each deletion when it was made (not worked out from a record being missing), or the person
    # chose "Delete all my data": many deletions at once aren't held back.
    explicit_deletes: bool = False


class Rejected(BaseModel):
    kind: RecordKind
    id: str
    reason: str
    # The server's newer copy, so the device can take it.
    current: "ServerChange"


class ServerChange(BaseModel):
    kind: RecordKind
    id: str
    updated_at: datetime
    deleted: bool
    payload: dict[str, Any] | None
    seq: int


class Skipped(BaseModel):
    """A change the server couldn't take. `reason`: `unknown_kind` (a newer app's kind; send it again after a server
    update), `too_large`, `invalid`, or `mass_delete` (held back: too many deletions at once)."""

    kind: str
    id: str
    reason: str
    message: str


class PushResponse(BaseModel):
    accepted: int
    rejected: list[Rejected]
    skipped: list[Skipped] = []
    cursor: int


class PullResponse(BaseModel):
    changes: list[ServerChange]
    cursor: int
    has_more: bool
