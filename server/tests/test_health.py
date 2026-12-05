from httpx import AsyncClient


async def test_health(client: AsyncClient) -> None:
    assert (await client.get("/health")).json() == {"status": "ok"}
    assert (await client.get("/health/ready")).json() == {"database": "ok", "redis": "ok", "storage": "ok"}
