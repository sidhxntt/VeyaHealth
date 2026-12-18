"""Care+: answers (whole or streamed), short takes, and goal/check/challenge ideas.

Each request counts against two limits: 20 a minute (CARE_REQUESTS_PER_MINUTE) and the person's tokens for the day,
India time (CARE_DAILY_TOKENS, default 200,000). Every answer's tokens are logged and added to `ai_usage`. When the
model (and its fallback) declines, Care+ says it can't help with that one.
"""

import asyncio
import contextlib
import json
import time
from collections.abc import AsyncIterator, Awaitable, Callable

from fastapi import APIRouter, HTTPException, status
from fastapi.responses import StreamingResponse

from app.api.deps import CurrentUser, SessionDep
from app.config import get_settings
from app.db import SessionLocal
from app.models import User
from app.observability import metrics
from app.schemas.care import AskRequest, AskResponse, IdeasRequest, IdeasResponse, MealRequest, MealResponse, TakeRequest, TakeResponse
from app.services import care, magazine, ratelimit, usage
from app.services.llm import LLM, LLMDeclined, LLMError, OfflineLLM, get_llm, metering, start_meter

router = APIRouter(prefix="/v1/care", tags=["care"])

DECLINED = "I can't help with that one. Ask me about your symptoms, records, medicines or habits."
BUSY = "Care+ can't answer right now. Try again soon."


async def _allow(session: SessionDep, user: User) -> None:
    if not get_settings().feature_care:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Care+ is taking a short break. Try again later.")
    # Retry-After tells the app not to send the same question again by itself (it retries only a short wait).
    if not await ratelimit.allow(user.id, "care", get_settings().care_requests_per_minute):
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS,
            "Too many questions at once. Try again in a minute.",
            headers={"Retry-After": str(60 - int(time.time() % 60) or 1)},
        )
    if await usage.over_cap(session, user.id):
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS, "Care+ has answered a lot today. Try again tomorrow.", headers={"Retry-After": "3600"}
        )


def _outcome(llm: LLM, result: str) -> None:
    metrics.care_requests.labels(result="offline" if isinstance(llm, OfflineLLM) and result == "answered" else result).inc()


async def _run[T](session: SessionDep, user: User, llm: LLM, call: Callable[[], Awaitable[T]], busy: str = BUSY) -> T:
    """Runs one model call, counting its tokens against today's cap. Declines and failures become HTTP errors."""
    with metering() as meter:
        try:
            result = await call()
        except LLMDeclined:
            _outcome(llm, "declined")
            raise
        except LLMError:
            _outcome(llm, "error")
            raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, busy) from None
        finally:
            await usage.add(session, user.id, meter, "care")
    _outcome(llm, "answered")
    return result


# Counts still being saved for streams that ended early (kept so the tasks aren't collected mid-flight).
_counting: set[asyncio.Future] = set()


async def _count(user_id, meter) -> None:  # type: ignore[no-untyped-def]
    async with SessionLocal() as fresh:
        await usage.add(fresh, user_id, meter, "care")


@router.post("/answer", response_model=AskResponse)
async def answer(body: AskRequest, session: SessionDep, user: CurrentUser) -> AskResponse:
    # Safety first: a message about self-harm gets its help lines even past the limits or with Care+ switched off.
    safety = care.screen(body)
    if safety.crisis:
        return AskResponse(answer=safety.message or "", safety=safety, model="safety")
    await _allow(session, user)
    llm = get_llm()
    system, messages = care.conversation(body, safety, await magazine.article_for(body.topic.id if body.topic else None))
    try:
        text = care.with_doctor_note(await _run(session, user, llm, lambda: llm.complete(system, messages)))
    except LLMDeclined:
        text = DECLINED
    if safety.urgent and safety.message:
        text = f"{safety.message}\n\n{text}"
    if safety.earlier_crisis and not safety.urgent and safety.message:
        text = f"{text}\n\n{safety.message}"
    return AskResponse(answer=text, safety=safety, model=llm.name)


@router.post("/answer/stream")
async def answer_stream(body: AskRequest, session: SessionDep, user: CurrentUser) -> StreamingResponse:
    """The same answer as Server-Sent Events: `delta` events with text as it's
    written, then one `done` event with the safety block."""
    safety = care.screen(body)
    if not safety.crisis:
        await _allow(session, user)
    llm = get_llm()
    user_id = user.id
    # A magazine story the chat is about, read now: the request's session closes once the response starts.
    article = None if safety.crisis else await magazine.article_for(body.topic.id if body.topic else None)

    def event(name: str, data: dict) -> str:
        return f"event: {name}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"

    async def events() -> AsyncIterator[str]:
        if safety.crisis:
            yield event("delta", {"text": safety.message})
        else:
            if safety.urgent:
                yield event("delta", {"text": f"{safety.message}\n\n"})
            system, messages = care.conversation(body, safety, article)
            meter = start_meter()
            try:
                written: list[str] = []
                async for piece in llm.stream(system, messages):
                    written.append(piece)
                    yield event("delta", {"text": piece})
                # The afterthoughts can only come once the answer has: it's already on screen.
                if care.needs_doctor_note("".join(written)):
                    yield event("delta", {"text": f"\n\n{care.DOCTOR_NOTE}"})
                if safety.earlier_crisis and safety.message:
                    yield event("delta", {"text": f"\n\n{safety.message}"})
                _outcome(llm, "answered")
            except LLMDeclined:
                _outcome(llm, "declined")
                yield event("delta", {"text": DECLINED})
            except LLMError:
                _outcome(llm, "error")
                yield event("error", {"detail": BUSY})
            finally:
                # The request's session is closed once the response starts: count on a fresh one. In a task of its
                # own, so it still lands when the chat was closed halfway and this request is being cancelled.
                counting = asyncio.ensure_future(_count(user_id, meter))
                _counting.add(counting)
                counting.add_done_callback(_counting.discard)
                with contextlib.suppress(asyncio.CancelledError):
                    await asyncio.shield(counting)
        yield event("done", {"safety": safety.model_dump(), "model": "safety" if safety.crisis else llm.name})

    return StreamingResponse(events(), media_type="text/event-stream", headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


@router.post("/take", response_model=TakeResponse)
async def take(body: TakeRequest, session: SessionDep, user: CurrentUser) -> TakeResponse:
    # An insight is built from the app's own records, but a symptom note's words travel in
    # its summary. If they read as self-harm, no take is written: the app keeps the one it
    # ships with, and the chat is where the help lines belong.
    if care.is_crisis(f"{body.topic.title} {body.topic.summary}"):
        return TakeResponse(take="", model="safety")
    await _allow(session, user)
    llm = get_llm()
    try:
        return TakeResponse(
            take=await _run(session, user, llm, lambda: care.take(llm, body), "Care+ can't answer right now."), model=llm.name
        )
    except LLMDeclined:
        return TakeResponse(take="", model=llm.name)


@router.post("/ideas", response_model=IdeasResponse)
async def ideas(body: IdeasRequest, session: SessionDep, user: CurrentUser) -> IdeasResponse:
    await _allow(session, user)
    llm = get_llm()
    try:
        return IdeasResponse(
            ideas=await _run(session, user, llm, lambda: care.ideas(llm, body), "Care+ can't answer right now."), model=llm.name
        )
    except LLMDeclined:
        return IdeasResponse(ideas=[], model=llm.name)


@router.post("/meal", response_model=MealResponse)
async def meal(body: MealRequest, session: SessionDep, user: CurrentUser) -> MealResponse:
    """My Fitness: the foods in a meal photo, for the person to check before logging. Read and not kept."""
    # Before the limits: `_allow` reserves a hold against today's cap, and a photo
    # turned away after that would leave the hold counting for ten minutes.
    if not care.image_ok(body):
        raise HTTPException(422, "That doesn't look like a photo.")
    await _allow(session, user)
    llm = get_llm()
    try:
        return MealResponse(
            items=await _run(session, user, llm, lambda: care.meal(llm, body), "Couldn't read the photo right now."), model=llm.name
        )
    except LLMDeclined:
        return MealResponse(items=[], model=llm.name)
