"""Documents: pages of one document read together (group, page and page count), one row per page the app sent
(unique client id, so a repeated upload can't make a copy), the file's hash for spotting the same file twice, and
what the stuck-document sweep needs (when reading started, how many tries).

Revision ID: 0005
Revises: 0004
Create Date: 2026-12-05 16:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0005"
down_revision: str | None = "0004"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("documents", sa.Column("group_id", sa.String(length=64), nullable=True))
    op.add_column("documents", sa.Column("page_index", sa.Integer(), nullable=True))
    op.add_column("documents", sa.Column("page_count", sa.Integer(), nullable=True))
    op.add_column("documents", sa.Column("content_hash", sa.String(length=64), nullable=True))
    op.add_column("documents", sa.Column("reading_since", sa.DateTime(timezone=True), nullable=True))
    op.add_column("documents", sa.Column("attempts", sa.Integer(), server_default="0", nullable=False))
    # Uploads repeated before this had no key and could be stored twice: keep the first of each, and take the
    # client id off the copies (their files stay, and go with the account or when the app deletes them).
    op.execute(
        """
        UPDATE documents SET client_id = NULL
        WHERE id IN (
            SELECT id FROM (
                SELECT id, row_number() OVER (PARTITION BY user_id, client_id ORDER BY created_at, id) AS n
                FROM documents WHERE client_id IS NOT NULL
            ) copies WHERE n > 1
        )
        """
    )
    op.create_unique_constraint("uq_documents_user_id_client_id", "documents", ["user_id", "client_id"])
    op.create_index("ix_documents_user_id_group_id", "documents", ["user_id", "group_id"], unique=False)


def downgrade() -> None:
    op.drop_index("ix_documents_user_id_group_id", table_name="documents")
    op.drop_constraint("uq_documents_user_id_client_id", "documents", type_="unique")
    op.drop_column("documents", "attempts")
    op.drop_column("documents", "reading_since")
    op.drop_column("documents", "content_hash")
    op.drop_column("documents", "page_count")
    op.drop_column("documents", "page_index")
    op.drop_column("documents", "group_id")
