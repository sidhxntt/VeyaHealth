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

    @field_validator("payload")
    @classmethod
    def _size(cls, value: dict[str, Any] | None) -> dict[str, Any] | None:
        import json

        if value is not None and len(json.dumps(value, separators=(",", ":"))) > MAX_PAYLOAD_BYTES:
            raise ValueError("payload is larger than 256 KB")
        return value


class PushRequest(BaseModel):
    changes: list[Change] = Field(max_length=500)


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


class PushResponse(BaseModel):
    accepted: int
    rejected: list[Rejected]
    cursor: int


class PullResponse(BaseModel):
    changes: list[ServerChange]
    cursor: int
    has_more: bool
