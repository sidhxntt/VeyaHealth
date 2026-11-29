"""Care+: answers (whole or streamed), short takes, and goal/check/challenge ideas."""

import json
from collections.abc import AsyncIterator

from fastapi import APIRouter, HTTPException, status
from fastapi.responses import StreamingResponse

from app.api.deps import CurrentUser
from app.config import get_settings
from app.schemas.care import AskRequest, AskResponse, IdeasRequest, IdeasResponse, MealRequest, MealResponse, TakeRequest, TakeResponse
from app.services import care, ratelimit
from app.services.llm import LLMError, get_llm

router = APIRouter(prefix="/v1/care", tags=["care"])


async def _limit(user: CurrentUser) -> None:
    # TODO(care-usage): also cap tokens per user per day, and log the tokens each request uses.
    if not await ratelimit.allow(user.id, "care", get_settings().care_requests_per_minute):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "Too many questions at once. Try again in a minute.")


@router.post("/answer", response_model=AskResponse)
async def answer(body: AskRequest, user: CurrentUser) -> AskResponse:
    await _limit(user)
    llm = get_llm()
    safety = care.screen(body)
    if safety.crisis:
        return AskResponse(answer=safety.message or "", safety=safety, model="safety")
    system, messages = care.conversation(body)
    try:
        text = await llm.complete(system, messages)
    except LLMError:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Care+ can't answer right now. Try again soon.") from None
    if safety.urgent and safety.message:
        text = f"{safety.message}\n\n{text}"
    return AskResponse(answer=text, safety=safety, model=llm.name)


@router.post("/answer/stream")
async def answer_stream(body: AskRequest, user: CurrentUser) -> StreamingResponse:
    """The same answer as Server-Sent Events: `delta` events with text as it's
    written, then one `done` event with the safety block."""
    await _limit(user)
    llm = get_llm()
    safety = care.screen(body)

    def event(name: str, data: dict) -> str:
        return f"event: {name}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"

    async def events() -> AsyncIterator[str]:
        if safety.crisis:
            yield event("delta", {"text": safety.message})
        else:
            if safety.urgent:
                yield event("delta", {"text": f"{safety.message}\n\n"})
            system, messages = care.conversation(body)
            try:
                async for piece in llm.stream(system, messages):
                    yield event("delta", {"text": piece})
            except LLMError:
                yield event("error", {"detail": "Care+ can't answer right now. Try again soon."})
        yield event("done", {"safety": safety.model_dump(), "model": "safety" if safety.crisis else llm.name})

    return StreamingResponse(events(), media_type="text/event-stream", headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


@router.post("/take", response_model=TakeResponse)
async def take(body: TakeRequest, user: CurrentUser) -> TakeResponse:
    await _limit(user)
    llm = get_llm()
    try:
        return TakeResponse(take=await care.take(llm, body), model=llm.name)
    except LLMError:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Care+ can't answer right now.") from None


@router.post("/ideas", response_model=IdeasResponse)
async def ideas(body: IdeasRequest, user: CurrentUser) -> IdeasResponse:
    await _limit(user)
    llm = get_llm()
    try:
        return IdeasResponse(ideas=await care.ideas(llm, body), model=llm.name)
    except LLMError:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Care+ can't answer right now.") from None


@router.post("/meal", response_model=MealResponse)
async def meal(body: MealRequest, user: CurrentUser) -> MealResponse:
    """My Fitness: the foods in a meal photo, for the person to check before logging. Read and not kept."""
    await _limit(user)
    if not care.image_ok(body):
        raise HTTPException(422, "That doesn't look like a photo.")
    llm = get_llm()
    try:
        return MealResponse(items=await care.meal(llm, body), model=llm.name)
    except LLMError:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Couldn't read the photo right now.") from None
