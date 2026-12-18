"""Documents: the text of a PDF page the app rendered as a picture, sent with it and kept encrypted, so the page is
read from its own text instead of by OCR.

Revision ID: 0007
Revises: 0006
Create Date: 2026-12-07 13:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0007"
down_revision: str | None = "0006"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column("documents", sa.Column("text_layer", sa.LargeBinary(), nullable=True))


def downgrade() -> None:
    op.drop_column("documents", "text_layer")
