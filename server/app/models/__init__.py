"""All tables, imported here so Alembic and `create_all` see them."""

from app.models.document import Document, DocumentStatus
from app.models.record import Record, RecordKind
from app.models.user import Identity, RefreshToken, User

__all__ = ["Document", "DocumentStatus", "Identity", "Record", "RecordKind", "RefreshToken", "User"]
