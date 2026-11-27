from typing import Literal

from pydantic import BaseModel, Field


class Topic(BaseModel):
    """What the chat is about, as the app's CareTopic (or a symptom note)."""

    id: str = Field(max_length=200)
    source: str | None = Field(default=None, max_length=40)
    title: str = Field(max_length=300)
    summary: str = Field(default="", max_length=4000)


class Turn(BaseModel):
    role: Literal["user", "care"]
    text: str = Field(max_length=4000)


class AskRequest(BaseModel):
    question: str = Field(min_length=1, max_length=2000)
    topic: Topic | None = None
    # The Health Profile as text, built on the device (HealthContext), so the
    # answer is grounded in the person's own records.
    profile: str | None = Field(default=None, max_length=12000)
    history: list[Turn] = Field(default_factory=list, max_length=20)
    # ISO region for help lines ("IN", "US", ...). Defaults to India.
    region: str | None = Field(default=None, min_length=2, max_length=2)


class HelpLine(BaseModel):
    name: str
    number: str
    detail: str = ""


class Safety(BaseModel):
    crisis: bool = False
    urgent: bool = False
    message: str | None = None
    lines: list[HelpLine] = Field(default_factory=list)


class AskResponse(BaseModel):
    answer: str
    safety: Safety
    model: str


class TakeRequest(BaseModel):
    topic: Topic
    profile: str | None = Field(default=None, max_length=12000)


class TakeResponse(BaseModel):
    take: str
    model: str


class IdeasRequest(BaseModel):
    kind: Literal["goals", "checks", "challenges"]
    area: str | None = Field(default=None, max_length=60)
    profile: str | None = Field(default=None, max_length=12000)
    count: int = Field(default=5, ge=1, le=10)


class IdeasResponse(BaseModel):
    ideas: list[str]
    model: str
