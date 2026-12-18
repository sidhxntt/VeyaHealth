"""The weekly health magazine: one issue a week, written from the web (no personal data).

Revision ID: 0008
Revises: 0007
Create Date: 2026-12-07 16:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0008"
down_revision: str | None = "0007"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "magazine_issues",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("week", sa.Date(), nullable=False),
        sa.Column("content", sa.JSON(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.PrimaryKeyConstraint("id", name=op.f("pk_magazine_issues")),
    )
    op.create_index(op.f("ix_magazine_issues_week"), "magazine_issues", ["week"], unique=True)


def downgrade() -> None:
    op.drop_index(op.f("ix_magazine_issues_week"), table_name="magazine_issues")
    op.drop_table("magazine_issues")
