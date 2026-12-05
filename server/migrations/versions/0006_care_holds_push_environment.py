"""Care+ holds (tokens set aside while a question is answered, so parallel questions can't pass the daily cap
together), and push devices limited to the two APNs environments (rows with anything else are dropped: the app
registers again on its next launch).

Revision ID: 0006
Revises: 0005
Create Date: 2026-12-05 18:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0006"
down_revision: str | None = "0005"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("ai_usage", sa.Column("reserved_tokens", sa.Integer(), server_default="0", nullable=False))
    op.add_column("ai_usage", sa.Column("reserved_at", sa.DateTime(timezone=True), nullable=True))
    op.execute("DELETE FROM devices WHERE environment IS NULL OR environment NOT IN ('sandbox', 'production')")
    op.create_check_constraint(op.f("ck_devices_environment"), "devices", "environment IN ('sandbox', 'production')")


def downgrade() -> None:
    op.drop_constraint(op.f("ck_devices_environment"), "devices", type_="check")
    op.drop_column("ai_usage", "reserved_at")
    op.drop_column("ai_usage", "reserved_tokens")
