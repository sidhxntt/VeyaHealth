import uuid
from datetime import datetime

from pydantic import BaseModel, Field


class AppleSignIn(BaseModel):
    identity_token: str = Field(min_length=20)
    # The raw nonce the app generated (it sent SHA-256 of it to Apple).
    nonce: str | None = None
    # Apple only sends the name on the very first sign-in, to the app.
    name: str | None = Field(default=None, max_length=120)
    device_name: str | None = Field(default=None, max_length=120)


class GoogleSignIn(BaseModel):
    id_token: str = Field(min_length=20)
    device_name: str | None = Field(default=None, max_length=120)


class DevSignIn(BaseModel):
    email: str = Field(pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$", max_length=320)
    name: str | None = Field(default=None, max_length=120)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=20)


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"  # noqa: S105
    expires_in: int
    user_id: uuid.UUID
    is_new_user: bool = False


class Me(BaseModel):
    id: uuid.UUID
    email: str | None
    display_name: str | None
    providers: list[str]
    created_at: datetime


class MeUpdate(BaseModel):
    display_name: str | None = Field(default=None, max_length=120)
