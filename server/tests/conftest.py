"""Tests run against a real Postgres and Redis (the `db` and `redis` services
in Docker, or local ones). Documents are processed inline instead of by the
worker, and the offline model stands in for Claude."""

import os
import tempfile

os.environ["ENV"] = "test"
# Never the app's own DATABASE_URL: the tests drop and recreate every table.
os.environ["DATABASE_URL"] = os.environ.get("TEST_DATABASE_URL", "postgresql+asyncpg://veyawell:veyawell@localhost:5432/veyawell_test")
os.environ["REDIS_URL"] = os.environ.get("TEST_REDIS_URL", "redis://localhost:6379/15")
os.environ["STORAGE_DIR"] = tempfile.mkdtemp(prefix="veyawell-storage-")
os.environ["ANTHROPIC_API_KEY"] = ""

from collections.abc import AsyncIterator  # noqa: E402

import pytest  # noqa: E402
from httpx import ASGITransport, AsyncClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.db import Base, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.services import jobs, ratelimit  # noqa: E402
from app.services.documents import pipeline  # noqa: E402


@pytest.fixture(scope="session", autouse=True)
async def schema() -> AsyncIterator[None]:
    async with engine.begin() as connection:
        await connection.run_sync(Base.metadata.drop_all)
        await connection.run_sync(Base.metadata.create_all)
    yield
    await engine.dispose()


@pytest.fixture(autouse=True)
async def clean(monkeypatch: pytest.MonkeyPatch) -> AsyncIterator[None]:
    async def inline(document_id):  # type: ignore[no-untyped-def]
        await pipeline.process_document(document_id)

    monkeypatch.setattr(jobs, "enqueue_document", inline)
    await ratelimit.redis().flushdb()
    yield
    async with engine.begin() as connection:
        await connection.execute(text("TRUNCATE users, identities, refresh_tokens, records, documents CASCADE"))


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
