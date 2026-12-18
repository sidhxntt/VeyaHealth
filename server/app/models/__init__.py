"""All tables, imported here so Alembic and `create_all` see them."""

from app.models.device import Device
from app.models.document import Document, DocumentStatus
from app.models.magazine import MagazineIssue
from app.models.record import Record, RecordKind
from app.models.usage import AiUsage, IdempotencyKey
from app.models.user import AccountMerge, Identity, RefreshToken, User

__all__ = [
    "AccountMerge",
    "AiUsage",
    "IdempotencyKey",
    "Device",
    "Document",
    "DocumentStatus",
    "Identity",
    "MagazineIssue",
    "Record",
    "RecordKind",
    "RefreshToken",
    "User",
]
