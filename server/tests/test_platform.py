"""What came over from Veya Money's backend: Claude through Anthropic's SDK, Care+'s daily cap, linking and merging
accounts, revoking Sign in with Apple, Idempotency-Key, the app's config, metrics, /admin, the nightly cleanup,
Sentry's scrubbing and the production checks."""

import hashlib
import uuid
from collections.abc import AsyncIterator, Iterator
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import pytest
from httpx import AsyncClient
from sqlalchemy import func, select

from app import worker
from app.api.routes import care as care_routes
from app.config import Settings, get_settings, production_problems
from app.db import SessionLocal
from app.models import AiUsage, Document, IdempotencyKey, Identity, Record, RefreshToken, User
from app.observability import sentry
from app.schemas.care import AskRequest, Topic, Turn
from app.security import apple
from app.services import accounts, care, usage
from app.services.llm import AnthropicLLM, LLMDeclined, Message, metering
from tests.conftest import bearer, sign_in
from tests.test_auth import fake_jwks, provider_token  # noqa: F401  (the fixture fakes Apple's and Google's keys)

APPLE = "https://appleid.apple.com"
BUNDLE = "in.veyastudio.veyahealth"


async def _user_id(client: AsyncClient, tokens: dict) -> uuid.UUID:
    return uuid.UUID((await client.get("/v1/me", headers=bearer(tokens))).json()["id"])


# ---------------------------------------------------------------- Claude through the SDK


class FakeMessages:
    def __init__(self, stop_reason: str = "end_turn") -> None:
        self.params: dict = {}
        self.stop_reason = stop_reason
        self.usage = SimpleNamespace(input_tokens=120, output_tokens=30)

    async def create(self, **params: object) -> SimpleNamespace:
        self.params = params
        return SimpleNamespace(
            stop_reason=self.stop_reason,
            usage=self.usage,
            content=[SimpleNamespace(type="thinking"), SimpleNamespace(type="text", text="Drink water. ")],
        )


def fake_claude(stop_reason: str = "end_turn") -> tuple[AnthropicLLM, FakeMessages]:
    messages = FakeMessages(stop_reason)
    client = SimpleNamespace(beta=SimpleNamespace(messages=messages))
    return AnthropicLLM("key", "claude-sonnet-5-5", 30, client=client), messages  # type: ignore[arg-type]


async def test_claude_is_asked_like_veya_money_asks_it() -> None:
    llm, messages = fake_claude()
    with metering() as meter:
        text = await llm.complete("system", [Message("user", "hi")], max_tokens=300)
    assert text == "Drink water."
    params = messages.params
    assert params["model"] == "claude-sonnet-5-5"
    assert params["output_config"] == {"effort": "low"}
    assert params["fallbacks"] == "default" and params["betas"] == ["server-side-fallback-2026-07-01"]
    # Thinking shares max_tokens with the reply: never less than 2,000.
    assert params["max_tokens"] == 2000
    assert (meter.input, meter.output) == (120, 30)


async def test_care_caches_the_rules_and_profile_but_not_each_chat() -> None:
    llm, messages = fake_claude()
    messages.usage = SimpleNamespace(input_tokens=40, output_tokens=30, cache_read_input_tokens=1500, cache_creation_input_tokens=60)
    profile = "Lab results: LDL 134 mg/dL on 10 Aug"
    ask = AskRequest(
        question="And my sleep?",
        profile=profile,
        topic=Topic(id="ldl", title="LDL 134", summary="Above range"),
        history=[Turn(role="user", text="Is my LDL OK?"), Turn(role="care", text="It's a little high.")],
    )
    system, turns = care.conversation(ask)
    with metering() as meter:
        await llm.complete(system, turns)
    params = messages.params
    # A cache point after the rules and the profile, and Anthropic's moving one at the end of the chat so far.
    assert params["cache_control"] == {"type": "ephemeral"}
    stable, extra = params["system"]
    assert stable["cache_control"] == {"type": "ephemeral"} and care.SYSTEM in stable["text"] and "LDL 134 mg/dL" in stable["text"]
    assert "This chat is about: LDL 134" in extra["text"] and "cache_control" not in extra
    # The cap counts every prompt token, cached or not; the meter also says what the cache did.
    assert (meter.input, meter.output, meter.cached, meter.written) == (1600, 30, 1500, 60)

    # Another chat, an insight card and the ideas list share the cached part byte for byte.
    other, _ = care.conversation(AskRequest(question="?", profile=profile, topic=Topic(id="sleep", title="Sleep")))
    card = care._context(profile, "Steps", "Down this week")
    ideas = care._context(profile, None, None, extra="Return only JSON")
    assert other.stable == card.stable == ideas.stable == system.stable
    assert "This chat is about: Sleep" in other and "Return only JSON" in ideas

    # Documents and meal photos are read once each: no cache points (writing one costs more than reading).
    await llm.complete("Read this document.", [Message("user", "hi")])
    assert messages.params["system"] == "Read this document." and "cache_control" not in messages.params


class FakeStream:
    """What `messages.stream(...)` gives: events to read, then the final message."""

    def __init__(self, events: list, final: SimpleNamespace) -> None:
        self.events, self.final = events, final

    async def __aenter__(self) -> "FakeStream":
        return self

    async def __aexit__(self, *error: object) -> bool:
        return False

    async def __aiter__(self) -> AsyncIterator[SimpleNamespace]:
        for event in self.events:
            yield event

    async def get_final_message(self) -> SimpleNamespace:
        return self.final


async def test_an_answer_closed_halfway_still_counts() -> None:
    llm, messages = fake_claude()
    events = [
        SimpleNamespace(type="message_start", message=SimpleNamespace(usage=SimpleNamespace(input_tokens=500, output_tokens=1))),
        SimpleNamespace(type="text", text="a" * 400),
        SimpleNamespace(type="text", text="b" * 400),
    ]
    final = SimpleNamespace(stop_reason="end_turn", usage=SimpleNamespace(input_tokens=500, output_tokens=210), content=[])
    messages.stream = lambda **params: FakeStream(events, final)  # type: ignore[attr-defined]
    # Closed after the first piece: the prompt, and what was written so far at four characters a token.
    with metering() as meter:
        answer = llm.stream("system", [Message("user", "hi")])
        assert await anext(answer) == "a" * 400
        await answer.aclose()
    assert (meter.input, meter.output) == (500, 100)
    # Read to the end: the exact count, not the estimate on top of it.
    with metering() as meter:
        pieces = [piece async for piece in llm.stream("system", [Message("user", "hi")])]
    assert "".join(pieces) == "a" * 400 + "b" * 400 and (meter.input, meter.output) == (500, 210)
    # Cut off at the model's limit: the answer says so.
    final.stop_reason = "max_tokens"
    pieces = [piece async for piece in llm.stream("system", [Message("user", "hi")])]
    assert "ran out of room" in pieces[-1]


async def test_a_declined_answer_raises() -> None:
    llm, _ = fake_claude("refusal")
    with pytest.raises(LLMDeclined):
        await llm.complete("system", [Message("user", "hi")])


# ---------------------------------------------------------------- Care+'s cap


class CountingLLM:
    name = "counting"

    def __init__(self, declined: bool = False) -> None:
        self.declined = declined
        self.calls = 0

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 2000) -> str:
        self.calls += 1
        from app.services import llm as llm_module

        llm_module._count(SimpleNamespace(input_tokens=900, output_tokens=100))
        if self.declined:
            raise LLMDeclined("no")
        return "An answer."

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 2000) -> AsyncIterator[str]:
        yield await self.complete(system, messages)


async def test_care_counts_tokens_and_stops_at_the_daily_cap(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    fake = CountingLLM()
    monkeypatch.setattr(care_routes, "get_llm", lambda: fake)
    monkeypatch.setattr(get_settings(), "care_daily_tokens", 1500)
    ask = {"question": "Is my sleep OK?"}
    assert (await client.post("/v1/care/answer", json=ask, headers=bearer(user))).status_code == 200
    async with SessionLocal() as session:
        row = await session.get(AiUsage, (await _user_id(client, user), usage.today()))
        assert row is not None and (row.input_tokens, row.output_tokens) == (900, 100)
    assert (await client.post("/v1/care/answer", json=ask, headers=bearer(user))).status_code == 200
    over = await client.post("/v1/care/answer", json=ask, headers=bearer(user))
    assert over.status_code == 429 and "tomorrow" in over.json()["detail"]
    # The app waits this out instead of asking again in ten seconds.
    assert over.headers["retry-after"] == "3600"
    assert fake.calls == 2
    # Safety never waits for the cap.
    crisis = await client.post("/v1/care/answer", json={"question": "I want to kill myself"}, headers=bearer(user))
    assert crisis.status_code == 200 and crisis.json()["safety"]["crisis"]


async def test_care_declined_and_switched_off(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(care_routes, "get_llm", lambda: CountingLLM(declined=True))
    reply = await client.post("/v1/care/answer", json={"question": "?"}, headers=bearer(user))
    assert reply.status_code == 200 and reply.json()["answer"] == care_routes.DECLINED
    monkeypatch.setattr(get_settings(), "feature_care", False)
    assert (await client.post("/v1/care/answer", json={"question": "?"}, headers=bearer(user))).status_code == 503


# ---------------------------------------------------------------- linking and merging


async def _apple(client: AsyncClient, sub: str = "apple-1", **extra: object) -> dict:
    nonce = "nonce-0123456789"
    token = provider_token(APPLE, BUNDLE, sub=sub, nonce=hashlib.sha256(nonce.encode()).hexdigest())
    return {"identity_token": token, "nonce": nonce, **extra}


async def test_link_google_to_an_apple_account(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios.apps.googleusercontent.com"])
    tokens = (await client.post("/v1/auth/apple", json=await _apple(client))).json()
    google = provider_token("https://accounts.google.com", "ios.apps.googleusercontent.com", sub="g-1")
    linked = await client.post("/v1/me/link/google", json={"id_token": google}, headers=bearer(tokens))
    assert linked.status_code == 200 and linked.json()["providers"] == ["apple", "google"]
    # Google now opens the same account.
    again = (await client.post("/v1/auth/google", json={"id_token": google})).json()
    assert again["user_id"] == tokens["user_id"]


async def test_linking_a_used_sign_in_offers_a_merge(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "google_client_ids", ["ios.apps.googleusercontent.com"])
    google = provider_token("https://accounts.google.com", "ios.apps.googleusercontent.com", sub="g-2")
    other = (await client.post("/v1/auth/google", json={"id_token": google})).json()
    change = {"kind": "symptom_note", "id": "n1", "updated_at": "2026-12-01T10:00:00Z", "payload": {"text": "headache"}}
    shared = {"kind": "setting", "id": "me", "updated_at": "2026-12-01T10:00:00Z", "payload": {"onboarding.done": True}}
    await client.post("/v1/sync/push", json={"changes": [change, shared]}, headers=bearer(other))

    mine = (await client.post("/v1/auth/apple", json=await _apple(client, sub="apple-2"))).json()
    my_setting = {**shared, "payload": {"notify.sound": False}, "updated_at": "2026-12-02T10:00:00Z"}
    await client.post("/v1/sync/push", json={"changes": [my_setting]}, headers=bearer(mine))

    refused = await client.post("/v1/me/link/google", json={"id_token": google}, headers=bearer(mine))
    assert refused.status_code == 409
    assert refused.json()["detail"] == {
        "code": "google_in_use",
        "message": "This Google account already has its own Veya Health account.",
        "can_merge": True,
    }
    merged = await client.post("/v1/me/link/google", json={"id_token": google, "merge": True}, headers=bearer(mine))
    assert merged.status_code == 200 and merged.json()["providers"] == ["apple", "google"]

    async with SessionLocal() as session:
        me = await _user_id(client, mine)
        assert await session.get(User, uuid.UUID(other["user_id"])) is None
        rows = {r.client_id + ":" + r.kind: r.payload for r in (await session.scalars(select(Record).where(Record.user_id == me))).all()}
        # The other account's note moved over; where both had settings, this account's values stayed.
        assert rows["n1:symptom_note"] == {"text": "headache"}
        assert rows["me:setting"]["notify.sound"] is False
    # The merged account's sessions ended.
    assert (await client.get("/v1/me", headers=bearer(other))).status_code == 401


# ---------------------------------------------------------------- Sign in with Apple, server side


async def test_apple_code_is_kept_and_revoked_on_delete(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    calls: list[tuple[str, dict]] = []

    async def form(path: str, fields: dict[str, str]) -> SimpleNamespace:
        calls.append((path, fields))
        return SimpleNamespace(status_code=200, json=lambda: {"refresh_token": "apple-refresh-123"})

    monkeypatch.setattr(apple, "ready", lambda: True)
    monkeypatch.setattr(apple, "_form", form)
    tokens = (await client.post("/v1/auth/apple", json=await _apple(client, sub="apple-3", authorization_code="code-1234567890"))).json()
    assert calls[0] == ("/auth/token", {"code": "code-1234567890", "grant_type": "authorization_code"})
    async with SessionLocal() as session:
        stored = await session.scalar(select(Identity).where(Identity.subject == "apple-3"))
        assert stored is not None and stored.apple_refresh_token == "apple-refresh-123"
    assert (await client.delete("/v1/me", headers=bearer(tokens))).status_code == 204
    assert calls[-1] == ("/auth/revoke", {"token": "apple-refresh-123", "token_type_hint": "refresh_token"})


async def test_apple_without_a_key_does_nothing() -> None:
    assert not apple.ready()
    assert await apple.exchange_code("code") is None
    assert await apple.revoke("token") is False


# ---------------------------------------------------------------- Idempotency-Key


async def test_a_repeated_write_is_replayed(client: AsyncClient, user: dict) -> None:
    headers = {**bearer(user), "Idempotency-Key": "write-1"}
    first = await client.patch("/v1/me", json={"display_name": "Priya Sharma"}, headers=headers)
    second = await client.patch("/v1/me", json={"display_name": "Priya Sharma"}, headers=headers)
    assert first.status_code == second.status_code == 200
    assert second.json() == first.json() and second.headers.get("idempotent-replay") == "true"
    other = await client.post("/v1/devices", json={"token": "ab" * 32, "environment": "sandbox"}, headers=headers)
    assert other.status_code == 400
    async with SessionLocal() as session:
        saved = await session.scalar(select(IdempotencyKey))
        # Stored replies are encrypted.
        assert saved is not None and b"Priya" not in (saved.body or b"")


async def test_a_limit_reply_isnt_kept_under_its_key(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    """A 429 says "not now": kept for a day under the key, the same request would never get through."""
    monkeypatch.setattr(care_routes, "get_llm", lambda: CountingLLM())
    monkeypatch.setattr(get_settings(), "care_requests_per_minute", 1)
    ask = {"question": "Is my sleep OK?"}
    assert (await client.post("/v1/care/answer", json=ask, headers={**bearer(user), "Idempotency-Key": "ask-1"})).status_code == 200
    again = {**bearer(user), "Idempotency-Key": "ask-2"}
    limited = await client.post("/v1/care/answer", json=ask, headers=again)
    assert limited.status_code == 429 and int(limited.headers["retry-after"]) in range(1, 61)
    # The limit has passed: the same key is answered, not replayed.
    monkeypatch.setattr(get_settings(), "care_requests_per_minute", 20)
    answered = await client.post("/v1/care/answer", json=ask, headers=again)
    assert answered.status_code == 200 and answered.headers.get("idempotent-replay") is None


async def test_a_sync_push_with_a_key_is_simply_run_again(client: AsyncClient, user: dict) -> None:
    """A sync push is safe to repeat by itself: its key (the app sends one) claims and stores nothing."""
    headers = {**bearer(user), "Idempotency-Key": "push-1"}
    change = {"changes": [{"kind": "symptom_note", "id": "n9", "updated_at": "2026-12-01T10:00:00Z", "payload": {"text": "x"}}]}
    first = await client.post("/v1/sync/push", json=change, headers=headers)
    again = await client.post("/v1/sync/push", json=change, headers=headers)
    assert first.status_code == again.status_code == 200
    assert again.json()["accepted"] == 1 and again.json()["rejected"] == [] and "idempotent-replay" not in again.headers
    async with SessionLocal() as session:
        assert await session.scalar(select(func.count()).select_from(IdempotencyKey)) == 0
    pulled = (await client.get("/v1/sync/pull", headers=bearer(user))).json()["changes"]
    assert [c["id"] for c in pulled] == ["n9"]


# ---------------------------------------------------------------- the app's config, metrics, /admin


async def test_app_config(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "min_app_version", "1.2")
    reply = await client.get("/v1/app/config", headers={**bearer(user), "X-iOS-Version": "27.1"})
    assert reply.json() == {
        "minimum_version": "1.2",
        "app_store_url": None,
        "features": {"care": True, "document_reading": True, "magazine": True},
    }
    assert reply.headers["cache-control"] == "public, max-age=300"
    metrics_text = (await client.get("/metrics")).text
    assert 'veyahealth_app_opens_total{ios="27.1"}' in metrics_text
    assert 'veyahealth_http_requests_total{method="GET",route="/v1/app/config",status="200"}' in metrics_text


async def test_request_ids(client: AsyncClient) -> None:
    assert (await client.get("/health", headers={"X-Request-Id": "abc-12345678"})).headers["x-request-id"] == "abc-12345678"
    assert len((await client.get("/health", headers={"X-Request-Id": "bad id!"})).headers["x-request-id"]) == 32


async def test_metrics_token_and_production(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "metrics_token", "t" * 20)
    assert (await client.get("/metrics")).status_code == 401
    assert (await client.get("/metrics", headers={"Authorization": "Bearer " + "t" * 20})).status_code == 200
    monkeypatch.setattr(get_settings(), "metrics_token", "")
    monkeypatch.setattr(get_settings(), "env", "production")
    assert (await client.get("/metrics")).status_code == 404


async def test_admin(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    user_id = await _user_id(client, user)
    assert (await client.get(f"/admin/users/{user_id}")).status_code == 404
    monkeypatch.setattr(get_settings(), "admin_token", "a" * 40)
    assert (await client.get(f"/admin/users/{user_id}", headers={"Authorization": "Bearer wrong"})).status_code == 401
    glance = (await client.get(f"/admin/users/{user_id}", headers={"Authorization": "Bearer " + "a" * 40})).json()
    assert glance["providers"] == ["dev"] and glance["sessions"] == 1 and glance["user"]["has_email"]
    assert "email" not in glance["user"]


# ---------------------------------------------------------------- housekeeping, Sentry, production


async def test_cleanup_clears_old_rows(client: AsyncClient, user: dict) -> None:
    user_id = await _user_id(client, user)
    long_ago = datetime.now(UTC) - timedelta(days=200)
    async with SessionLocal() as session:
        session.add(AiUsage(user_id=user_id, day=usage.today() - timedelta(days=120), input_tokens=1, output_tokens=1))
        session.add(AiUsage(user_id=user_id, day=usage.today(), input_tokens=1, output_tokens=1))
        session.add(IdempotencyKey(user_id=user_id, key="old", method="POST", path="/x", status=200, created_at=long_ago))
        session.add(RefreshToken(user_id=user_id, family_id=uuid.uuid4(), token_hash="h" * 64, expires_at=long_ago))
        await session.commit()
    removed = await worker.cleanup_job.__wrapped__({})
    assert removed == {"idempotency_keys": 1, "refresh_tokens": 1, "ai_usage": 1, "tombstones": 0}
    async with SessionLocal() as session:
        assert await session.scalar(select(func.count()).select_from(AiUsage)) == 1


def test_sentry_scrubs_everything_personal() -> None:
    event = {
        "request": {"method": "POST", "url": "https://api/v1/care/answer?q=chest+pain", "data": {"question": "x"}, "headers": {"a": "b"}},
        "user": {"id": "u1", "email": "p@example.com", "ip_address": "1.2.3.4"},
        "extra": {"body": "secret"},
        "exception": {"values": [{"type": "ValueError", "value": "bad row\nLDL 134", "stacktrace": {"frames": [{"vars": {"x": 1}}]}}]},
        "breadcrumbs": {"values": [{"category": "console"}, {"category": "http", "data": {"url": "https://x/y?token=1", "body": "z"}}]},
    }
    clean = sentry.scrub_event(event)
    assert clean["request"] == {"method": "POST", "url": "https://api/v1/care/answer"}
    assert clean["user"] == {"id": "u1"} and "extra" not in clean
    assert clean["exception"]["values"][0]["value"] == "LDL 134" or "vars" not in clean["exception"]["values"][0]["stacktrace"]["frames"][0]
    assert clean["breadcrumbs"]["values"] == []


def test_production_refuses_development_settings() -> None:
    problems = production_problems(
        Settings(
            env="production",
            s3_bucket="",
            s3_access_key="veyahealth",
            cors_origins="*",
            jwt_secret="",
            encryption_keys="",
            anthropic_api_key="",
        )
    )
    assert len(problems) == 6
    assert (
        production_problems(
            Settings(
                env="production",
                jwt_secret="x" * 40,
                encryption_keys="k",
                anthropic_api_key="a",
                s3_bucket="b",
                s3_access_key="real",
                s3_secret_key="real-secret",
                cors_origins="",
            )
        )
        == []
    )


async def test_merge_moves_documents(client: AsyncClient) -> None:
    first, second = await sign_in(client, "one@example.com"), await sign_in(client, "two@example.com")
    one, two = await _user_id(client, first), await _user_id(client, second)
    async with SessionLocal() as session:
        session.add(Document(user_id=two, kind="lab_report", status="ready", content_type="image/png", size_bytes=1, storage_key="k"))
        await session.commit()
        into = await session.get_one(User, one)
        await accounts.merge_accounts(session, into=into, from_id=two)
        await session.commit()
        assert await session.scalar(select(func.count()).select_from(Document).where(Document.user_id == one)) == 1


async def test_apple_code_is_kept_for_the_merge_resend(client: AsyncClient, monkeypatch: pytest.MonkeyPatch) -> None:
    exchanged: list[str] = []

    async def exchange(code: str) -> str:
        exchanged.append(code)
        return "apple-refresh-9"

    monkeypatch.setattr(apple, "exchange_code", exchange)
    await client.post("/v1/auth/apple", json=await _apple(client, sub="apple-9"))
    mine = await sign_in(client, "nine@example.com")
    body = await _apple(client, sub="apple-9", authorization_code="code-0987654321")
    assert (await client.post("/v1/me/link/apple", json=body, headers=bearer(mine))).status_code == 409
    assert exchanged == []
    assert (await client.post("/v1/me/link/apple", json={**body, "merge": True}, headers=bearer(mine))).status_code == 200
    assert exchanged == ["code-0987654321"]


# ---------------------------------------------------------------- operations: Redis down, floods, caps, keys

DEAD_REDIS = "redis://127.0.0.1:1/0"


@pytest.fixture
def redis_down(monkeypatch: pytest.MonkeyPatch) -> Iterator[None]:
    """Redis can't be reached: the limiter and the job queue point at a closed port."""
    from redis.asyncio import Redis

    from app.services import jobs, ratelimit

    monkeypatch.setattr(ratelimit, "_redis", Redis.from_url(DEAD_REDIS, socket_timeout=1, socket_connect_timeout=1))
    monkeypatch.setattr(jobs, "_pool", None)
    monkeypatch.setattr(get_settings(), "redis_url", DEAD_REDIS)
    ratelimit.reset_fallback()
    yield
    ratelimit.reset_fallback()


async def test_limits_hold_with_redis_down(client: AsyncClient, user: dict, redis_down: None, monkeypatch: pytest.MonkeyPatch) -> None:
    from app.services import ratelimit

    someone = uuid.uuid4()
    assert [await ratelimit.allow(someone, "care", 2) for _ in range(3)] == [True, True, False]
    # Care+ itself: past the per-minute limit it says no, instead of letting everything through.
    monkeypatch.setattr(care_routes, "get_llm", lambda: CountingLLM())
    monkeypatch.setattr(get_settings(), "care_requests_per_minute", 1)
    ask = {"question": "Is my sleep OK?"}
    assert (await client.post("/v1/care/answer", json=ask, headers=bearer(user))).status_code == 200
    assert (await client.post("/v1/care/answer", json=ask, headers=bearer(user))).status_code == 429


async def test_queue_down_is_a_503(client: AsyncClient, user: dict, redis_down: None, monkeypatch: pytest.MonkeyPatch) -> None:
    from app.services import jobs

    started = datetime.now(UTC)
    with pytest.raises(jobs.QueueUnavailable):
        await jobs._enqueue("process_document_job", "x")
    assert datetime.now(UTC) - started < timedelta(seconds=5)

    async def unavailable(*args: object) -> None:
        raise jobs.QueueUnavailable

    monkeypatch.setattr(jobs, "enqueue_push", unavailable)
    reply = await client.post("/v1/devices/test", headers=bearer(user))
    assert reply.status_code == 503 and reply.headers["retry-after"] == "30"
    assert "Try again" in reply.json()["detail"]
    ready = await client.get("/health/ready")
    assert ready.status_code == 503 and ready.json()["redis"] == "down"


async def test_database_down_is_a_503(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    from sqlalchemy.exc import OperationalError

    from app.services import sync as sync_service

    async def down(*args: object, **kwargs: object) -> None:
        raise OperationalError("SELECT", {}, ConnectionRefusedError("refused"))

    monkeypatch.setattr(sync_service, "pull", down)
    reply = await client.get("/v1/sync/pull", headers=bearer(user))
    assert reply.status_code == 503 and reply.headers["retry-after"] == "30"


async def test_sync_and_upload_floods_are_limited(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "sync_pushes_per_minute", 2)
    monkeypatch.setattr(get_settings(), "sync_pulls_per_minute", 3)
    monkeypatch.setattr(get_settings(), "uploads_per_minute", 1)
    change = {"changes": [{"kind": "symptom_note", "id": "f1", "updated_at": "2026-12-01T10:00:00Z", "payload": {"text": "x"}}]}
    pushes = [(await client.post("/v1/sync/push", json=change, headers=bearer(user))).status_code for _ in range(3)]
    assert pushes == [200, 200, 429]
    pulls = [await client.get("/v1/sync/pull", headers=bearer(user)) for _ in range(4)]
    assert [reply.status_code for reply in pulls] == [200, 200, 200, 429]
    assert 1 <= int(pulls[-1].headers["retry-after"]) <= 60
    # Each person has their own count.
    other = await sign_in(client, "rohan@example.com")
    assert (await client.post("/v1/sync/push", json=change, headers=bearer(other))).status_code == 200
    # Uploads: the limit is checked before the form is even looked at.
    form = {"kind": "not-a-kind"}
    files = {"file": ("x.png", b"not really a png", "image/png")}
    assert (await client.post("/v1/documents", data=form, files=files, headers=bearer(user))).status_code == 422
    assert (await client.post("/v1/documents", data=form, files=files, headers=bearer(user))).status_code == 429
    # Reading documents is limited separately, and more widely.
    assert (await client.get("/v1/documents", headers=bearer(user))).status_code == 200


async def test_oversized_bodies_are_refused_before_reading(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "max_body_mb", 1)
    big = b'{"question": "' + b"a" * (1024 * 1024 + 10) + b'"}'
    declared = await client.post("/v1/care/answer", content=big, headers={**bearer(user), "Content-Type": "application/json"})
    assert declared.status_code == 413

    async def chunks() -> AsyncIterator[bytes]:
        for _ in range(20):
            yield b"a" * 100_000

    streamed = await client.post("/v1/care/answer", content=chunks(), headers={**bearer(user), "Content-Type": "application/json"})
    assert streamed.status_code == 413
    # A sync push gets more room than other JSON.
    assert (
        await client.post("/v1/sync/push", content=big, headers={**bearer(user), "Content-Type": "application/json"})
    ).status_code == 422


async def test_parallel_questions_cant_pass_the_cap_together(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    import asyncio

    from app.services.llm import Meter

    user_id = await _user_id(client, user)
    monkeypatch.setattr(get_settings(), "care_daily_tokens", 10_000)
    monkeypatch.setattr(get_settings(), "care_hold_tokens", 6_000)
    async with SessionLocal() as session:
        session.add(AiUsage(user_id=user_id, day=usage.today(), input_tokens=5_000, output_tokens=0))
        await session.commit()

    async def ask() -> bool:
        async with SessionLocal() as session:
            return await usage.over_cap(session, user_id)

    results = await asyncio.gather(*(ask() for _ in range(6)))
    # One question holds 6,000 of the 5,000 left; the others see the hold and are refused.
    assert results.count(False) == 1

    # The hold becomes the real count once the answer is done.
    async with SessionLocal() as session:
        await session.execute(AiUsage.__table__.update().values(reserved_tokens=0))
        await session.commit()
        assert await usage.over_cap(session, user_id) is False
        row = await session.get(AiUsage, (user_id, usage.today()), populate_existing=True)
        assert row is not None and row.reserved_tokens == 6_000
        await usage.add(session, user_id, Meter(input=400, output=100), "care")
        row = await session.get(AiUsage, (user_id, usage.today()), populate_existing=True)
        assert row is not None and (row.input_tokens, row.output_tokens, row.reserved_tokens) == (5_400, 100, 0)

    # A hold left by a request that never finished stops counting after a while.
    async with SessionLocal() as session:
        stale = datetime.now(UTC) - usage.HOLD_LIFETIME - timedelta(minutes=1)
        await session.execute(AiUsage.__table__.update().values(reserved_tokens=50_000, reserved_at=stale))
        await session.commit()
    assert await ask() is False


async def test_daily_cap_counts_in_the_persons_time_zone(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    from zoneinfo import ZoneInfo

    assert usage.zone("Europe/London") == ZoneInfo("Europe/London")
    for bad in (None, "", "Not/AZone", "../etc/passwd", "x" * 100):
        assert usage.zone(bad) == usage.INDIA
    monkeypatch.setattr(care_routes, "get_llm", lambda: CountingLLM())
    user_id = await _user_id(client, user)
    for name in ("Pacific/Kiritimati", "Pacific/Pago_Pago"):
        reply = await client.post("/v1/care/answer", json={"question": "Hi"}, headers={**bearer(user), "X-Time-Zone": name})
        assert reply.status_code == 200
    async with SessionLocal() as session:
        days = {row.day for row in await usage.usage_rows(session, user_id)}
    # UTC+14 and UTC-11 are never on the same date.
    assert days == {datetime.now(ZoneInfo("Pacific/Kiritimati")).date(), datetime.now(ZoneInfo("Pacific/Pago_Pago")).date()}


async def test_a_new_time_zone_brings_no_fresh_allowance(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(care_routes, "get_llm", lambda: CountingLLM())
    monkeypatch.setattr(get_settings(), "care_daily_tokens", 1500)
    ask = {"question": "Is my sleep OK?"}
    east = {**bearer(user), "X-Time-Zone": "Pacific/Kiritimati"}
    assert (await client.post("/v1/care/answer", json=ask, headers=east)).status_code == 200
    assert (await client.post("/v1/care/answer", json=ask, headers=east)).status_code == 200
    assert (await client.post("/v1/care/answer", json=ask, headers=east)).status_code == 429
    # UTC-11 is on an earlier date, where nothing was counted: the date ahead of it counts all the same.
    west = await client.post("/v1/care/answer", json=ask, headers={**bearer(user), "X-Time-Zone": "Pacific/Pago_Pago"})
    assert west.status_code == 429


async def test_an_earlier_date_counts_only_when_it_was_written_today(client: AsyncClient, user: dict) -> None:
    user_id = await _user_id(client, user)
    # A zone where it's about noon, so "since today began" is well clear of midnight either way.
    offset = 12 - datetime.now(UTC).hour
    token = usage.use_zone(f"Etc/GMT{-offset:+d}")
    try:
        today = usage.today()
        began = datetime.combine(today, datetime.min.time(), tzinfo=usage._zone.get())
        table = AiUsage.__table__
        async with SessionLocal() as session:
            session.add(AiUsage(user_id=user_id, day=today - timedelta(days=1), input_tokens=4000, output_tokens=1000))
            await session.commit()
            # Yesterday's count, last written yesterday: someone who stayed in one zone. Today starts from nothing.
            await session.execute(table.update().where(table.c.user_id == user_id).values(updated_at=began - timedelta(hours=1)))
            await session.commit()
            assert await usage.tokens_today(session, user_id) == 0
            # Written an hour into today: it was counted under another zone's date, so today's cap counts it.
            await session.execute(table.update().where(table.c.user_id == user_id).values(updated_at=began + timedelta(hours=1)))
            await session.commit()
            assert await usage.tokens_today(session, user_id) == 5000
    finally:
        usage.reset_zone(token)


async def test_merge_carries_todays_usage_over(client: AsyncClient) -> None:
    first, second = await sign_in(client, "one@example.com"), await sign_in(client, "two@example.com")
    one, two = await _user_id(client, first), await _user_id(client, second)
    async with SessionLocal() as session:
        session.add(AiUsage(user_id=one, day=usage.today(), input_tokens=100, output_tokens=10))
        session.add(AiUsage(user_id=two, day=usage.today(), input_tokens=900, output_tokens=90))
        # Yesterday's count, last written yesterday (written today it would be another time zone's: `_other_dates`).
        written = datetime.now(UTC) - timedelta(days=1)
        session.add(AiUsage(user_id=two, day=usage.today() - timedelta(days=1), input_tokens=5, output_tokens=5, updated_at=written))
        await session.commit()
        await usage.merge_into(session, one, two)
        await session.commit()
        assert await usage.tokens_today(session, one) == 1_100
        assert await session.scalar(select(func.count()).select_from(AiUsage).where(AiUsage.user_id == two)) == 0
        assert await session.scalar(select(func.count()).select_from(AiUsage).where(AiUsage.user_id == one)) == 2


async def test_a_key_left_in_progress_is_taken_over(client: AsyncClient, user: dict) -> None:
    user_id = await _user_id(client, user)
    async with SessionLocal() as session:
        for key, age in (("stuck", timedelta(minutes=10)), ("running", timedelta(seconds=30))):
            session.add(
                IdempotencyKey(user_id=user_id, key=key, method="PATCH", path="/v1/me", status=0, created_at=datetime.now(UTC) - age)
            )
        await session.commit()
    change = {"display_name": "Priya"}
    running = await client.patch("/v1/me", json=change, headers={**bearer(user), "Idempotency-Key": "running"})
    assert running.status_code == 409 and running.headers["retry-after"] == "5"
    stuck = await client.patch("/v1/me", json=change, headers={**bearer(user), "Idempotency-Key": "stuck"})
    assert stuck.status_code == 200
    replay = await client.patch("/v1/me", json=change, headers={**bearer(user), "Idempotency-Key": "stuck"})
    assert replay.headers.get("idempotent-replay") == "true"


async def test_keys_check_and_rotation(
    client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    from cryptography.fernet import Fernet

    from app import keycheck
    from app.security import crypto

    change = {"changes": [{"kind": "symptom_note", "id": "k1", "updated_at": "2026-12-01T10:00:00Z", "payload": {"text": "x"}}]}
    assert (await client.post("/v1/sync/push", json=change, headers=bearer(user))).status_code == 200
    report = await keycheck.check()
    assert report.ok and set(report.by_key) == {1} and report.checked >= 1
    assert crypto._DEV_KEY not in report.summary()

    new = Fernet.generate_key().decode()
    # The keys the data was written with: the dev key, or ENCRYPTION_KEYS when the environment sets them.
    current = list(get_settings().encryption_keys) or [crypto._DEV_KEY]
    try:
        # A new key in front: old data is read by key 2 until it's rotated, then by key 1 alone.
        monkeypatch.setattr(get_settings(), "encryption_keys", [new, current[0]])
        crypto.cipher.cache_clear()
        assert set((await keycheck.check()).by_key) == {2}
        changed = await keycheck.rotate()
        assert changed.get("records.payload", 0) >= 1
        monkeypatch.setattr(get_settings(), "encryption_keys", [new])
        crypto.cipher.cache_clear()
        after = await keycheck.check()
        assert after.ok and set(after.by_key) == {1}
        assert (await client.get("/v1/sync/pull", headers=bearer(user))).status_code == 200

        # The wrong keys: reported, and production won't start on them.
        monkeypatch.setattr(get_settings(), "encryption_keys", [Fernet.generate_key().decode()])
        crypto.cipher.cache_clear()
        wrong = await keycheck.check()
        assert not wrong.ok and "UNREADABLE" in wrong.summary() and new not in wrong.summary()
        monkeypatch.setattr(get_settings(), "env", "production")
        with pytest.raises(RuntimeError):
            await keycheck.startup_check()
    finally:
        monkeypatch.undo()
        crypto.cipher.cache_clear()


def test_a_hosted_postgres_url_gets_the_async_driver() -> None:
    # Railway and the rest hand out postgres:// or postgresql://, which SQLAlchemy reads as the blocking
    # driver, and libpq's sslmode, which asyncpg doesn't take.
    from app.config import Settings

    def url(value: str) -> str:
        return Settings(database_url=value).database_url

    assert url("postgres://u:p@host:5432/db") == "postgresql+asyncpg://u:p@host:5432/db"
    assert url("postgresql://u:p@host:5432/db?sslmode=require") == "postgresql+asyncpg://u:p@host:5432/db?ssl=require"
    assert url("postgresql+asyncpg://u:p@host:5432/db") == "postgresql+asyncpg://u:p@host:5432/db"
