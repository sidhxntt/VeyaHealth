import uuid
from datetime import datetime

from pydantic import BaseModel, Field


class AppleSignIn(BaseModel):
    identity_token: str = Field(min_length=20)
    # The raw nonce the app generated (it sent SHA-256 of it to Apple).
    nonce: str | None = None
    # Apple's one-time code: swapped for Apple's refresh token, so the sign-in can be revoked if the account is deleted.
    authorization_code: str | None = Field(default=None, max_length=2000)
    # Apple only sends the name on the very first sign-in, to the app.
    name: str | None = Field(default=None, max_length=120)
    device_name: str | None = Field(default=None, max_length=120)


class GoogleSignIn(BaseModel):
    id_token: str = Field(min_length=20)
    # The nonce the app put in Google's sign-in request; Google copies it into the token as it is.
    nonce: str | None = None
    device_name: str | None = Field(default=None, max_length=120)


class DevSignIn(BaseModel):
    email: str = Field(pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$", max_length=320)
    name: str | None = Field(default=None, max_length=120)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=20)


class SignOutRequest(RefreshRequest):
    # The phone's APNs token: pushes to it stop with the sign-out (the app may send this later, after signing out
    # offline, when it can no longer call DELETE /v1/devices).
    device_token: str | None = Field(default=None, max_length=200)


class TokenPair(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"  # noqa: S105
    expires_in: int
    user_id: uuid.UUID
    is_new_user: bool = False
    # Accounts merged into this one: a phone still holding unsynced changes for one of them keeps them here.
    merged_ids: list[uuid.UUID] = []


class Me(BaseModel):
    id: uuid.UUID
    email: str | None
    display_name: str | None
    providers: list[str]
    created_at: datetime


class LinkApple(BaseModel):
    identity_token: str = Field(min_length=20)
    nonce: str | None = None
    authorization_code: str | None = Field(default=None, max_length=2000)
    # That Apple Account already has its own Veya Health account: merge it into this one.
    merge: bool = False


class LinkGoogle(BaseModel):
    id_token: str = Field(min_length=20)
    nonce: str | None = None
    merge: bool = False


class MeUpdate(BaseModel):
    display_name: str | None = Field(default=None, max_length=120)
