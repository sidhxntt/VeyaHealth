"""The language model behind Care+ and document extraction. With an
`ANTHROPIC_API_KEY` it calls Claude; without one (local dev, tests) a small
offline stand-in answers so everything still runs."""

import json
from collections.abc import AsyncIterator
from dataclasses import dataclass
from typing import Literal, Protocol

import httpx

from app.config import get_settings

API_URL = "https://api.anthropic.com/v1/messages"
API_VERSION = "2023-06-01"


@dataclass(frozen=True)
class Message:
    role: Literal["user", "assistant"]
    text: str


class LLMError(Exception):
    pass


class LLM(Protocol):
    name: str

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 800) -> str: ...

    def stream(self, system: str, messages: list[Message], max_tokens: int = 800) -> AsyncIterator[str]: ...

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 900) -> str: ...


class AnthropicLLM:
    name = "anthropic"

    def __init__(self, api_key: str, model: str, timeout: float) -> None:
        self._headers = {"x-api-key": api_key, "anthropic-version": API_VERSION, "content-type": "application/json"}
        self._model = model
        self._timeout = timeout

    def _body(self, system: str, messages: list[Message], max_tokens: int, stream: bool) -> dict:
        return {
            "model": self._model,
            "max_tokens": max_tokens,
            "system": system,
            "messages": [{"role": m.role, "content": m.text} for m in messages],
            "stream": stream,
        }

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 800) -> str:
        async with httpx.AsyncClient(timeout=self._timeout) as client:
            response = await client.post(API_URL, headers=self._headers, json=self._body(system, messages, max_tokens, False))
        if response.status_code != 200:
            raise LLMError(f"Model request failed ({response.status_code})")
        data = response.json()
        return "".join(block.get("text", "") for block in data.get("content", []) if block.get("type") == "text").strip()

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 900) -> str:
        """One question about one picture (a meal photo)."""
        body = {
            "model": self._model,
            "max_tokens": max_tokens,
            "system": system,
            "messages": [
                {
                    "role": "user",
                    "content": [
                        {"type": "image", "source": {"type": "base64", "media_type": media_type, "data": image_b64}},
                        {"type": "text", "text": prompt},
                    ],
                }
            ],
        }
        async with httpx.AsyncClient(timeout=self._timeout) as client:
            response = await client.post(API_URL, headers=self._headers, json=body)
        if response.status_code != 200:
            raise LLMError(f"Model request failed ({response.status_code})")
        data = response.json()
        return "".join(block.get("text", "") for block in data.get("content", []) if block.get("type") == "text").strip()

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 800) -> AsyncIterator[str]:
        async with httpx.AsyncClient(timeout=self._timeout) as client:
            async with client.stream(
                "POST", API_URL, headers=self._headers, json=self._body(system, messages, max_tokens, True)
            ) as response:
                if response.status_code != 200:
                    raise LLMError(f"Model request failed ({response.status_code})")
                async for line in response.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    try:
                        event = json.loads(line[5:].strip())
                    except json.JSONDecodeError:
                        continue
                    if event.get("type") == "content_block_delta" and event.get("delta", {}).get("type") == "text_delta":
                        yield event["delta"]["text"]


class OfflineLLM:
    """A stand-in with no network: calm, general replies, and empty JSON for
    extraction (the rule-based reader takes over). Never for real users."""

    name = "offline"

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 800) -> str:
        if "Return only JSON" in system:
            return "{}"
        question = messages[-1].text.strip() if messages else ""
        return (
            "Thanks for asking. I'm running in offline development mode, so this is a general answer rather than one "
            f'written for you. About "{question[:120]}": keep an eye on how it changes, look after sleep, water and '
            "movement, and talk to your doctor if it's severe, getting worse or worrying you."
        )

    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 900) -> str:
        # No eyes offline: nothing found, so the app asks the person to search instead.
        return "{}"

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 800) -> AsyncIterator[str]:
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
