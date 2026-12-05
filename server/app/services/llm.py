"""The language model behind Care+ and document reading. With an `ANTHROPIC_API_KEY` it calls Claude through
Anthropic's SDK; without one (local dev, tests) a small offline stand-in answers so everything still runs.

Every call adds the tokens it used to the current `Meter` (see `metering`), so Care+ can count them against the
person's daily cap and the worker can log what reading a document cost.

Care+ prompts are cached (see `System`): a follow-up in a chat, or the next insight card, re-sends the same rules and
Health Profile, and Claude reads them back from its cache at a tenth of the price instead of reading them again.
"""

import contextlib
import json
import logging
from collections.abc import AsyncIterator, Iterator
from contextvars import ContextVar
from dataclasses import dataclass
from typing import Any, Literal, Protocol

import anthropic

from app.config import get_settings

log = logging.getLogger(__name__)


@dataclass(frozen=True)
class Message:
    role: Literal["user", "assistant"]
    text: str


class System(str):
    """A system prompt whose start is cached. `stable` is the part that stays the same across a person's questions
    for a while (Care+'s rules and their Health Profile); `extra` is what changes from one question to the next (the
    chat's topic, a note for this answer, the JSON to return). It is still the whole prompt as one string, so code that
    only reads it needn't know."""

    stable: str
    extra: str

    def __new__(cls, stable: str, extra: str = "") -> "System":
        prompt = super().__new__(cls, "\n\n".join(part for part in (stable, extra) if part))
        prompt.stable = stable
        prompt.extra = extra
        return prompt


class LLMError(Exception):
    """The model couldn't be reached or failed: Care+ says to try again soon."""


class LLMDeclined(LLMError):
    """The model (and its fallback) declined to answer."""


@dataclass
class Meter:
    """Tokens used by the calls made while it's current. `input` is every prompt token, cached or not (so the daily
    cap means the same whatever the cache did); `cached` is how many of those were read from the cache, `written` how
    many were written to it."""

    input: int = 0
    output: int = 0
    calls: int = 0
    cached: int = 0
    written: int = 0

    @property
    def total(self) -> int:
        return self.input + self.output


_meter: ContextVar[Meter | None] = ContextVar("llm_meter", default=None)


@contextlib.contextmanager
def metering() -> Iterator[Meter]:
    """Counts the tokens of every model call made inside the block (and in tasks it starts)."""
    meter = Meter()
    token = _meter.set(meter)
    try:
        yield meter
    finally:
        _meter.reset(token)


def start_meter() -> Meter:
    """The same for a streamed answer: set inside the generator, so it lasts for the whole stream."""
    meter = Meter()
    _meter.set(meter)
    return meter


def _count(usage: Any) -> None:
    meter = _meter.get()
    if meter is None or usage is None:
        return
    cached = int(getattr(usage, "cache_read_input_tokens", 0) or 0)
    written = int(getattr(usage, "cache_creation_input_tokens", 0) or 0)
    # The API's `input_tokens` is only the part that was neither read from nor written to the cache.
    meter.input += int(getattr(usage, "input_tokens", 0) or 0) + cached + written
    meter.output += int(getattr(usage, "output_tokens", 0) or 0)
    meter.cached += cached
    meter.written += written
    meter.calls += 1


class LLM(Protocol):
    name: str

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 2000) -> str: ...

    def stream(self, system: str, messages: list[Message], max_tokens: int = 2000) -> AsyncIterator[str]: ...

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 2000) -> str: ...


# Models that take Anthropic's server-side fallback (`fallbacks: "default"`) on the Claude API: when the model
# declines, Anthropic's recommended fallback model answers in the same call.
FALLBACK_MODELS = {"claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-fable-5-1"}
FALLBACK_BETA = "server-side-fallback-2026-07-01"
# Thinking shares `max_tokens` with the reply: never ask for less than this, so a short answer isn't cut off.
MIN_TOKENS = 2000
# Five minutes, refreshed by every read: long enough for a chat's next question or the next insight card.
CACHE = {"type": "ephemeral"}


class AnthropicLLM:
    """Claude through Anthropic's SDK. Care+'s answers are short chat replies, so effort is low (quick and cheap);
    the SDK retries overloads and rate limits itself (twice)."""

    name = "anthropic"

    def __init__(self, api_key: str, model: str, timeout: float, client: anthropic.AsyncAnthropic | None = None) -> None:
        self._client = client or anthropic.AsyncAnthropic(api_key=api_key, max_retries=2, timeout=timeout)
        self._model = model

    def _params(self, system: str, messages: list[dict], max_tokens: int) -> dict:
        params: dict = {
            "model": self._model,
            "max_tokens": max(max_tokens, MIN_TOKENS),
            "system": system,
            "messages": messages,
            "output_config": {"effort": "low"},
        }
        if isinstance(system, System):
            # One cache point after the rules and the Health Profile, which every question from this person shares,
            # and one Anthropic moves to the end of the chat so far, which the next question in it starts with. A
            # prompt under 512 tokens (no profile yet) simply isn't cached.
            blocks = [{"type": "text", "text": system.stable, "cache_control": CACHE}]
            if system.extra:
                blocks.append({"type": "text", "text": system.extra})
            params |= {"system": blocks, "cache_control": CACHE}
        if self._model in FALLBACK_MODELS:
            params |= {"betas": [FALLBACK_BETA], "fallbacks": "default"}
        return params

    async def _create(self, params: dict) -> Any:
        try:
            message = await self._client.beta.messages.create(**params)
        except anthropic.APIStatusError as error:
            log.warning("anthropic error %s: %s", error.status_code, type(error).__name__)
            raise LLMError(f"Model request failed ({error.status_code})") from None
        except anthropic.APIError as error:
            log.warning("anthropic unreachable: %s", type(error).__name__)
            raise LLMError("Model request failed") from None
        _count(message.usage)
        if message.stop_reason == "refusal":
            raise LLMDeclined("The model declined")
        if message.stop_reason == "max_tokens":
            log.warning("model reply hit max_tokens")
        return message

    @staticmethod
    def _text(message: Any) -> str:
        return "".join(block.text for block in message.content if block.type == "text").strip()

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 2000) -> str:
        turns = [{"role": m.role, "content": m.text} for m in messages]
        return self._text(await self._create(self._params(system, turns, max_tokens)))

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 2000) -> str:
        """One question about one picture (a meal photo)."""
        content = [
            {"type": "image", "source": {"type": "base64", "media_type": media_type, "data": image_b64}},
            {"type": "text", "text": prompt},
        ]
        return self._text(await self._create(self._params(system, [{"role": "user", "content": content}], max_tokens)))

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 2000) -> AsyncIterator[str]:
        params = self._params(system, [{"role": m.role, "content": m.text} for m in messages], max_tokens)
        wrote = False
        try:
            async with self._client.beta.messages.stream(**params) as stream:
                async for event in stream:
                    if event.type == "text" and event.text:
                        wrote = True
                        yield event.text
                final = await stream.get_final_message()
        except anthropic.APIStatusError as error:
            log.warning("anthropic stream error %s: %s", error.status_code, type(error).__name__)
            raise LLMError(f"Model request failed ({error.status_code})") from None
        except anthropic.APIError as error:
            log.warning("anthropic stream failed: %s", type(error).__name__)
            raise LLMError("Model request failed") from None
        _count(final.usage)
        if final.stop_reason == "refusal" and not wrote:
            raise LLMDeclined("The model declined")


class OfflineLLM:
    """A stand-in with no network: calm, general replies, and empty JSON for
    extraction (the rule-based reader takes over). Never for real users."""

    name = "offline"

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 2000) -> str:
        if "Return only JSON" in system:
            return "{}"
        question = messages[-1].text.strip() if messages else ""
        return (
            "Thanks for asking. I'm running in offline development mode, so this is a general answer rather than one "
            f'written for you. About "{question[:120]}": keep an eye on how it changes, look after sleep, water and '
            "movement, and talk to your doctor if it's severe, getting worse or worrying you."
        )

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 2000) -> str:
        # No eyes offline: nothing found, so the app asks the person to search instead.
        return "{}"

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 2000) -> AsyncIterator[str]:
        text = await self.complete(system, messages, max_tokens)
        for word in text.split(" "):
            yield word + " "


_instance: LLM | None = None


def get_llm() -> LLM:
    global _instance
    if _instance is None:
        settings = get_settings()
        if settings.anthropic_api_key:
            _instance = AnthropicLLM(settings.anthropic_api_key, settings.llm_model, settings.llm_timeout_seconds)
        else:
            if settings.env == "production":
                raise RuntimeError("ANTHROPIC_API_KEY must be set in production")
            _instance = OfflineLLM()
    return _instance


def parse_json(text: str) -> dict:
    """The first JSON object in a model reply (tolerates code fences)."""
    start, end = text.find("{"), text.rfind("}")
    if start == -1 or end <= start:
        return {}
    try:
        value = json.loads(text[start : end + 1])
    except json.JSONDecodeError:
        return {}
    return value if isinstance(value, dict) else {}
