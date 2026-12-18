"""The weekly health magazine: one issue a week for everyone, written from what was found on the web that week
(see app/services/magazine.py). Nothing in it is about a person."""

import uuid
from datetime import date

from sqlalchemy import JSON, Date, Uuid
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, Timestamps


class MagazineIssue(Timestamps, Base):
    __tablename__ = "magazine_issues"

    id: Mapped[uuid.UUID] = mapped_column(Uuid, primary_key=True, default=uuid.uuid4)
    # The Monday of the week it's for (India time). One issue a week.
    week: Mapped[date] = mapped_column(Date, unique=True, index=True)
    # {"title": ..., "stories": [...]}: see `magazine.Issue`.
    content: Mapped[dict] = mapped_column(JSON)
