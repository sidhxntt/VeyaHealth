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
    # ISO region for help lines ("IN", "US", ...). Left out when the phone doesn't say
    # where it is, and then the lines are the emergency number rather than a guess.
    region: str | None = Field(default=None, min_length=2, max_length=2)


class HelpLine(BaseModel):
    name: str
    number: str
    detail: str = ""


class Safety(BaseModel):
    crisis: bool = False
    urgent: bool = False
    # Self-harm came up earlier in this chat, not in the question just asked: the answer
    # is the model's as usual, but the help lines stay on screen for the rest of it.
    earlier_crisis: bool = False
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


class MealRequest(BaseModel):
    """A meal photo from My Fitness, base64. Read once and not kept."""

    # About 6 MB of base64 at most; the app sends a 1024px JPEG (a few hundred KB).
    image: str = Field(min_length=100, max_length=8_000_000)
    media_type: Literal["image/jpeg", "image/png"] = "image/jpeg"


class MealItem(BaseModel):
    name: str = Field(max_length=120)
    grams: float = Field(ge=0, le=3000)
    calories: float = Field(ge=0, le=5000)
    protein: float = Field(default=0, ge=0, le=500)
    carbs: float = Field(default=0, ge=0, le=1000)
    fat: float = Field(default=0, ge=0, le=500)
    fibre: float = Field(default=0, ge=0, le=200)
    sugar: float = Field(default=0, ge=0, le=500)
    sodium: float = Field(default=0, ge=0, le=20000)
    sat_fat: float = Field(default=0, ge=0, le=300)


class MealResponse(BaseModel):
    items: list[MealItem]
    model: str
