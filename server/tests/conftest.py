"""Tests run against a real Postgres and Redis (the `db` and `redis` services
in Docker, or local ones). Documents are processed inline instead of by the
worker, and the offline model stands in for Claude."""

import os
import tempfile

os.environ["ENV"] = "test"
# Never the app's own DATABASE_URL: the tests drop and recreate every table.
os.environ["DATABASE_URL"] = os.environ.get(
    "TEST_DATABASE_URL", "postgresql+asyncpg://veyahealth:veyahealth@localhost:5432/veyahealth_test"
)
os.environ["REDIS_URL"] = os.environ.get("TEST_REDIS_URL", "redis://localhost:6379/15")
os.environ["STORAGE_DIR"] = tempfile.mkdtemp(prefix="veyahealth-storage-")
os.environ["ANTHROPIC_API_KEY"] = ""
# The tests never use the real keys from .env: each test sets what it needs.
for _name in (
    "APPLE_SIGNIN_KEY_ID",
    "APPLE_SIGNIN_KEY_PATH",
    "APNS_KEY_ID",
    "APNS_KEY_PATH",
    "GOOGLE_CLIENT_IDS",
    "SENTRY_DSN",
    "ADMIN_TOKEN",
    "METRICS_TOKEN",
    "LOKI_URL",
    "LOKI_USER",
    "LOKI_TOKEN",
    "MIN_APP_VERSION",
    "APP_STORE_URL",
):
    os.environ[_name] = ""

from collections.abc import AsyncIterator  # noqa: E402

import pytest  # noqa: E402
from httpx import ASGITransport, AsyncClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.db import Base, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.services import jobs, ratelimit  # noqa: E402
from app.services.documents import pipeline  # noqa: E402

# Pushes queued during a test, as (user ids, Push): the worker isn't running.
pushes: list = []


@pytest.fixture(scope="session", autouse=True)
async def schema() -> AsyncIterator[None]:
    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.drop_all)
        await connection.run_sync(Base.metadata.create_all)
    yield
    await engine.dispose()


@pytest.fixture(autouse=True)
async def clean(monkeypatch: pytest.MonkeyPatch) -> AsyncIterator[None]:
    async def inline(document_id, defer_by=None):  # type: ignore[no-untyped-def]
        # A read put off to wait for a document's other pages stays queued, as with no worker running.
        if defer_by is None:
            await pipeline.process_document(document_id)

    monkeypatch.setattr(jobs, "enqueue_document", inline)
    pushes.clear()

    async def queued(user_ids, message):  # type: ignore[no-untyped-def]
        pushes.append((user_ids, message))

    monkeypatch.setattr(jobs, "enqueue_push", queued)
    await ratelimit.redis().flushdb()
    yield
    async with engine.begin() as connection:
        await connection.execute(
            text(
                "TRUNCATE users, identities, refresh_tokens, records, documents, devices, ai_usage, idempotency_keys, magazine_issues CASCADE"
            )
        )


@pytest.fixture
async def client() -> AsyncIterator[AsyncClient]:
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as http:
        yield http


async def sign_in(client: AsyncClient, email: str = "priyanka@example.com") -> dict:
    response = await client.post("/v1/auth/dev", json={"email": email, "name": "Priyanka"})
    assert response.status_code == 200, response.text
    return response.json()


def bearer(tokens: dict) -> dict:
    return {"Authorization": f"Bearer {tokens['access_token']}"}


@pytest.fixture
async def user(client: AsyncClient) -> dict:
    return await sign_in(client)
