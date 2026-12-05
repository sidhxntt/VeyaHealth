"""Refresh tokens keep their replacement for a short grace window (encrypted), so a lost reply or two requests
refreshing at once get the same new pair instead of ending the session; and merged accounts are remembered, so a
phone still signed in to the merged-away account keeps its unsynced changes when it signs in to the kept one; and the
profile and settings records keep when each key last changed (encrypted), so they merge key by key.

Revision ID: 0004
Revises: 0003
Create Date: 2026-12-05 14:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0004"
down_revision: str | None = "0003"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Encrypted like the record payloads (EncryptedJSON is a LargeBinary underneath).
    op.add_column("refresh_tokens", sa.Column("replacement", sa.LargeBinary(), nullable=True))
    op.add_column("records", sa.Column("key_times", sa.LargeBinary(), nullable=True))
    op.create_table(
        "account_merges",
        sa.Column("merged_id", sa.Uuid(), nullable=False),
        sa.Column("into_id", sa.Uuid(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["into_id"], ["users.id"], name=op.f("fk_account_merges_into_id_users"), ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("merged_id", name=op.f("pk_account_merges")),
    )
    op.create_index(op.f("ix_account_merges_into_id"), "account_merges", ["into_id"], unique=False)


def downgrade() -> None:
    op.drop_index(op.f("ix_account_merges_into_id"), table_name="account_merges")
    op.drop_table("account_merges")
    op.drop_column("records", "key_times")
    op.drop_column("refresh_tokens", "replacement")
