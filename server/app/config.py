"""Settings, read from the environment (and `.env` in local dev)."""

import re
from functools import lru_cache
from pathlib import Path
from typing import Annotated, Literal

from pydantic import Field, ValidationInfo, field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    env: Literal["development", "test", "production"] = "development"
    log_level: str = "INFO"
    # One JSON object per log line (for Loki and production). Off: readable lines for `make logs`.
    log_json: bool | None = None
    # Also send logs straight to Grafana Cloud Loki, where no collector can read the container's output (Railway):
    # its base URL (https://logs-prod-xxx.grafana.net), instance id and an access policy token with logs:write.
    # Off unless all three are set.
    loki_url: str = ""
    loki_user: str = ""
    loki_token: str = ""

    database_url: str = "postgresql+asyncpg://veyahealth:veyahealth@localhost:5432/veyahealth"
    # Connections each process keeps to Postgres (the API and the worker each have their own pool).
    db_pool_size: int = 10
    redis_url: str = "redis://localhost:6379/0"

    # Tokens. Access tokens are short-lived JWTs; refresh tokens are opaque and rotate.
    jwt_secret: str = Field(default="dev-only-change-me-dev-only-change-me", min_length=32)
    access_token_minutes: int = 15
    refresh_token_days: int = 60

    # Encryption at rest: Fernet keys, newest first. Older keys still decrypt,
    # so keys can be rotated by putting a new one in front.
    encryption_keys: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # Sign in with Apple: the app's bundle id(s), checked as the token audience.
    apple_bundle_ids: Annotated[list[str], NoDecode] = Field(default_factory=lambda: ["in.veyastudio.veyahealth"])
    # The Sign in with Apple key (a .p8 in ./secrets): swaps Apple's one-time code at sign-in, and revokes the
    # Apple sign-in when the account is deleted (App Store rule 5.1.1(v)). Without it, sign-in still works.
    # Either the key's own text (APPLE_SIGNIN_KEY, for a host that keeps secrets as variables) or a file.
    apple_team_id: str = "NQ55M2U74M"
    apple_signin_key_id: str = ""
    apple_signin_key: str = ""
    apple_signin_key_path: str = ""
    # Push (APNs): a team key from developer.apple.com › Keys with Apple Push Notifications on, saved in ./secrets
    # or given as APNS_KEY. Without it, pushes are written to the worker's log instead of sent. The team is
    # `apple_team_id`; the topic is the first of `apple_bundle_ids`.
    apns_key_id: str = ""
    apns_key: str = ""
    apns_key_path: str = ""
    # Google Sign-In: OAuth client id(s) of the iOS app.
    google_client_ids: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # Care+ and document reading. No key: a built-in offline model answers
    # (fine for local dev and tests, not for real users).
    anthropic_api_key: str | None = None
    llm_model: str = "claude-sonnet-5-5"
    llm_timeout_seconds: float = 60
    care_requests_per_minute: int = 20
    # Care+ tokens (in + out) one person can use per day, in their own time zone (the app's X-Time-Zone; India
    # without one). Past it, Care+ answers 429 until their tomorrow.
    care_daily_tokens: int = 200_000

    # The oldest app version still allowed (e.g. 1.2): older apps show "Update Veya Health" (GET /v1/app/config).
    min_app_version: str = ""
    # Where the update screen sends people.
    app_store_url: str = ""
    # Switch a feature off without an App Store release: the app hides it and the server refuses it.
    feature_care: bool = True
    # Off: documents are still stored and synced, but read with rules only (no model).
    feature_document_reading: bool = True
    # Off: no weekly health magazine (the app hides its button and the server neither writes nor serves issues).
    feature_magazine: bool = True

    # Documents. With S3_BUCKET set they go to S3 (RustFS locally, `make up`); otherwise to the local disk.
    storage_dir: str = "/data/storage"
    s3_endpoint: str = ""
    s3_region: str = "ap-south-1"
    s3_bucket: str = ""
    s3_access_key: str = ""
    s3_secret_key: str = ""
    max_upload_mb: int = 15
    cors_origins: Annotated[list[str], NoDecode] = Field(default_factory=list)

    # Bearer token Prometheus sends to scrape /metrics. Unset: open in development, off in production.
    metrics_token: str = ""
    # Where the worker serves its own /metrics (it has no other HTTP server).
    metrics_port: int = 9464
    # Bearer token for /admin (failed jobs, one account at a glance). Unset: /admin doesn't exist.
    admin_token: str = ""

    # Sentry error reports for the API and the worker. Unset: Sentry stays off.
    sentry_dsn: str = ""
    # Defaults to ENV.
    sentry_environment: str = ""
    # Defaults to GIT_SHA, Railway's RAILWAY_GIT_COMMIT_SHA, or RELEASE, whichever is set.
    sentry_release: str = ""
    # Share of requests traced (0 to 1). 0: errors only, which keeps it cheap.
    sentry_traces_sample_rate: float = Field(default=0, ge=0, le=1)

    # Sessions and sync. A refresh token used again within this many seconds returns the same new pair (a lost
    # reply, or two requests refreshing at once) instead of ending the session as a stolen token would.
    # Longer than the app waits for a reply (30 s), or a retry after a lost reply would always land too late.
    refresh_grace_seconds: int = 300
    # How far ahead of the server's clock a change's `updated_at` may be; later ones are clamped to now, so a phone
    # with its clock set ahead can't win every conflict.
    sync_future_skew_seconds: int = 300
    # Deleting more than this many records within an hour, and more than half the account, needs the app to say it
    # meant to ("Delete all my data"): otherwise the deletions are held back as `mass_delete`.
    sync_mass_delete_threshold: int = 200

    # Flood limits per person (429 with Retry-After past them). Sync pages are 500 records, so a first pull of a
    # large account is tens of pulls; the app pushes a moment after each save.
    sync_pushes_per_minute: int = 60
    sync_pulls_per_minute: int = 120
    # Document uploads and retries (each starts a reading), per minute and per day (UTC). Reads and polls of
    # documents have their own, wider limit.
    # The app sends a document's pages back to back, up to 40 of them: the limit leaves room for two documents.
    uploads_per_minute: int = 120
    uploads_per_day: int = 300
    document_reads_per_minute: int = 600
    # Request bodies larger than this are refused (413) before they're read: JSON routes in general, and a sync push
    # (500 records). Uploads are capped at MAX_UPLOAD_MB (plus the form's overhead), Care+'s meal photo at 9 MB.
    max_body_mb: int = 2
    max_sync_push_mb: int = 16
    # Care+ holds this many tokens for each question while it's answered, so parallel questions can't all pass
    # the daily cap at once; the hold becomes the real count when the answer is done.
    care_hold_tokens: int = 6000
    # Document pages one person can upload in an hour (each may be read by the model), and how long the server
    # waits for the rest of a document's pages before reading the ones it has.
    document_pages_per_hour: int = 160
    document_page_wait_seconds: int = 45
    # How long a signed-in request's check (the person exists, the sign-in isn't revoked) is remembered in Redis, so
    # most requests skip both database reads. Signing out, revoking or deleting clears it at once. 0 turns it off.
    session_cache_seconds: int = 60
    # Documents the worker reads at once. Text recognition keeps a CPU busy, so more than one per CPU only makes each
    # slower; 0 means one per CPU the worker may use (its container's quota), at most 4.
    document_jobs: int = 0

    @field_validator("jwt_secret", "anthropic_api_key", "log_json", mode="before")
    @classmethod
    def _blank_is_unset(cls, value: object, info: ValidationInfo) -> object:
        # `JWT_SECRET=` in .env means "not set", not "an empty secret".
        if isinstance(value, str) and not value.strip():
            return cls.model_fields[info.field_name].get_default(call_default_factory=True)
        return value

    @field_validator("database_url")
    @classmethod
    def _asyncpg(cls, value: str) -> str:
        # A hosted Postgres (Railway, Heroku, Supabase) hands out `postgres://` or `postgresql://`, which
        # SQLAlchemy reads as the synchronous driver; everything here is async, so the driver is named.
        # libpq's `sslmode` isn't asyncpg's spelling either: SQLAlchemy's asyncpg dialect takes `ssl`.
        for old, new in (("postgres://", "postgresql://"), ("postgresql://", "postgresql+asyncpg://")):
            if value.startswith(old):
                value = new + value[len(old) :]
        return re.sub(r"([?&])sslmode=", r"\1ssl=", value)

    @field_validator("encryption_keys", "apple_bundle_ids", "google_client_ids", "cors_origins", mode="before")
    @classmethod
    def _split(cls, value: object) -> object:
        if isinstance(value, str):
            return [part.strip() for part in value.split(",") if part.strip()]
        return value

    @field_validator("min_app_version")
    @classmethod
    def _version(cls, value: str) -> str:
        if value and not re.fullmatch(r"\d+(\.\d+){0,2}", value):
            raise ValueError("MIN_APP_VERSION must look like 1.2 or 1.2.3")
        return value

    @field_validator("metrics_token")
    @classmethod
    def _metrics_token(cls, value: str) -> str:
        if value and len(value) < 16:
            raise ValueError("METRICS_TOKEN must be at least 16 characters")
        return value

    @field_validator("admin_token")
    @classmethod
    def _admin_token(cls, value: str) -> str:
        if value and len(value) < 32:
            raise ValueError("ADMIN_TOKEN must be at least 32 characters (openssl rand -hex 32)")
        return value

    @property
    def apple_signin_key_text(self) -> str:
        return _key_text(self.apple_signin_key, self.apple_signin_key_path)

    @property
    def apns_key_text(self) -> str:
        return _key_text(self.apns_key, self.apns_key_path)

    @property
    def is_dev(self) -> bool:
        return self.env in ("development", "test")

    @property
    def json_logs(self) -> bool:
        return self.log_json if self.log_json is not None else self.env == "production"

    @property
    def uses_s3(self) -> bool:
        return bool(self.s3_bucket)


def _key_text(inline: str, path: str) -> str:
    """An Apple .p8 key's text: the variable's own contents when it has them (a host that keeps secrets as
    variables, like Railway, can't mount a file; its `\\n` between the lines is written back), else the file it
    points at. Empty when neither is set, which leaves the feature switched off."""
    if inline.strip():
        return inline.replace("\\n", "\n")
    if path and Path(path).is_file():
        return Path(path).read_text()
    return ""


def production_problems(settings: Settings) -> list[str]:
    """Settings that are fine on a laptop but must never go live."""
    problems = []
    if settings.jwt_secret.startswith("dev-only"):
        problems.append("JWT_SECRET is the development default: make one with `make keys`")
    if not settings.encryption_keys:
        problems.append("ENCRYPTION_KEYS is empty: make one with `make keys` (the built-in key is for development only)")
    if not settings.anthropic_api_key:
        problems.append("ANTHROPIC_API_KEY is empty: Care+ would answer with the offline stand-in")
    if "*" in settings.cors_origins:
        problems.append('CORS_ORIGIN is "*": list the origins, or leave it empty (the app is native)')
    if not settings.uses_s3:
        problems.append("S3_BUCKET is empty: documents would go to the container's disk")
    if settings.s3_access_key == "veyahealth" or settings.s3_secret_key == "veyahealth-secret":  # noqa: S105
        problems.append("The S3 keys are the local storage ones")
    return problems


@lru_cache
def get_settings() -> Settings:
    return Settings()
