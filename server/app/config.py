"""Settings, read from the environment (and `.env` in local dev)."""

from functools import lru_cache
from typing import Annotated, Literal

from pydantic import Field, ValidationInfo, field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    env: Literal["development", "test", "production"] = "development"
    log_level: str = "INFO"

    database_url: str = "postgresql+asyncpg://veyawell:veyawell@localhost:5432/veyawell"
    redis_url: str = "redis://localhost:6379/0"

    # Tokens. Access tokens are short-lived JWTs; refresh tokens are opaque and rotate.
    jwt_secret: str = Field(default="dev-only-change-me-dev-only-change-me", min_length=32)
    access_token_minutes: int = 15
    refresh_token_days: int = 60

    # Encryption at rest: Fernet keys, newest first. Older keys still decrypt,
    # so keys can be rotated by putting a new one in front.
    encryption_keys: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # Sign in with Apple: the app's bundle id(s), checked as the token audience.
    apple_bundle_ids: Annotated[list[str], NoDecode] = Field(default_factory=lambda: ["com.invytt.veyawell"])
    # Google Sign-In: OAuth client id(s) of the iOS app.
    google_client_ids: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # Care+ and document extraction. No key: a built-in offline model answers
    # (fine for local dev and tests, not for real users).
    anthropic_api_key: str | None = None
    llm_model: str = "claude-sonnet-5-5"
    llm_timeout_seconds: float = 60
    care_requests_per_minute: int = 20

    storage_dir: str = "/data/storage"
    max_upload_mb: int = 15
    cors_origins: Annotated[list[str], NoDecode] = Field(default_factory=list)

    @field_validator("jwt_secret", "anthropic_api_key", mode="before")
    @classmethod
    def _blank_is_unset(cls, value: object, info: ValidationInfo) -> object:
        # `JWT_SECRET=` in .env means "not set", not "an empty secret".
        if isinstance(value, str) and not value.strip():
            return cls.model_fields[info.field_name].get_default(call_default_factory=True)
        return value

    @field_validator("encryption_keys", "apple_bundle_ids", "google_client_ids", "cors_origins", mode="before")
    @classmethod
    def _split(cls, value: object) -> object:
        if isinstance(value, str):
            return [part.strip() for part in value.split(",") if part.strip()]
        return value

    @property
    def is_dev(self) -> bool:
        return self.env in ("development", "test")


@lru_cache
def get_settings() -> Settings:
    return Settings()
