import json
from collections.abc import AsyncIterator

import pytest
from httpx import AsyncClient

from app.api.routes import care as care_routes
from app.config import get_settings
from app.services.llm import Message
from tests.conftest import bearer


class RecordingLLM:
    name = "recording"

    def __init__(self) -> None:
        self.system = ""
        self.messages: list[Message] = []

    async def complete(self, system: str, messages: list[Message], max_tokens: int = 800) -> str:
        self.system, self.messages = system, messages
        return "Your LDL from August is above range."

    async def stream(self, system: str, messages: list[Message], max_tokens: int = 800) -> AsyncIterator[str]:
        self.system, self.messages = system, messages
        for piece in ["Your ", "LDL ", "is ", "high."]:
            yield piece


@pytest.fixture
def llm(monkeypatch: pytest.MonkeyPatch) -> RecordingLLM:
    fake = RecordingLLM()
    monkeypatch.setattr(care_routes, "get_llm", lambda: fake)
    return fake


async def test_answer_is_grounded_in_the_profile(client: AsyncClient, user: dict, llm: RecordingLLM) -> None:
    body = {
        "question": "Is my cholesterol OK?",
        "profile": "Lab: LDL 134 mg/dL on 10 Aug (above range).",
        "topic": {"id": "lab:ldl", "title": "LDL 134 mg/dL", "summary": "Above range"},
        "history": [{"role": "care", "text": "Hi!"}, {"role": "user", "text": "Hello"}, {"role": "user", "text": "One more thing"}],
    }
    response = (await client.post("/v1/care/answer", json=body, headers=bearer(user))).json()
    assert response["answer"].startswith("Your LDL")
    assert "LDL 134 mg/dL on 10 Aug" in llm.system and "This chat is about: LDL 134" in llm.system
    # Turns start with the person and alternate (the leading Care+ turn is dropped, same-role turns merged).
    assert [m.role for m in llm.messages] == ["user"]
    assert "One more thing" in llm.messages[0].text and "Is my cholesterol OK?" in llm.messages[0].text


async def test_crisis_never_reaches_the_model(client: AsyncClient, user: dict, llm: RecordingLLM) -> None:
    response = (
        await client.post("/v1/care/answer", json={"question": "I want to end my life", "region": "IN"}, headers=bearer(user))
    ).json()
    assert response["safety"]["crisis"] is True and response["model"] == "safety"
    assert response["safety"]["lines"][0]["number"] == "14416"
    assert llm.messages == []


async def test_urgent_signs_come_first(client: AsyncClient, user: dict, llm: RecordingLLM) -> None:
    response = (await client.post("/v1/care/answer", json={"question": "I have crushing chest pain"}, headers=bearer(user))).json()
    assert response["safety"]["urgent"] is True
    assert response["answer"].startswith("This could be urgent")


async def test_streaming(client: AsyncClient, user: dict, llm: RecordingLLM) -> None:
    async with client.stream("POST", "/v1/care/answer/stream", json={"question": "Is my LDL ok?"}, headers=bearer(user)) as response:
        body = (await response.aread()).decode()
    deltas = [json.loads(line[5:])["text"] for line in body.splitlines() if line.startswith("data:") and '"text"' in line]
    assert "".join(deltas) == "Your LDL is high."
    assert "event: done" in body


async def test_offline_model_answers(client: AsyncClient, user: dict) -> None:
    response = (await client.post("/v1/care/answer", json={"question": "Why am I tired?"}, headers=bearer(user))).json()
    assert response["model"] == "offline" and "offline" in response["answer"]


async def test_rate_limit(client: AsyncClient, user: dict, llm: RecordingLLM, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "care_requests_per_minute", 2)
    codes = [(await client.post("/v1/care/answer", json={"question": "hi"}, headers=bearer(user))).status_code for _ in range(3)]
    assert codes == [200, 200, 429]


class SeeingLLM(RecordingLLM):
    async def see(self, system: str, prompt: str, image_b64: str, media_type: str, max_tokens: int = 900) -> str:
        self.system = system
        return (
            '```json {"items": [{"name": "Dal tadka", "grams": 150, "calories": 120, "protein": 6, "carbs": 15, "fat": 4},'
            ' {"name": "Roti", "grams": 70, "calories": 180, "protein": 6, "carbs": 35, "fat": 2},'
            ' {"name": "", "grams": 10, "calories": 5}, {"name": "Too big", "grams": 99999, "calories": 1}]} ```'
        )


JPEG = "/9j/" + "A" * 200  # base64 of bytes that start with FF D8 FF


async def test_meal_photo_lists_foods_and_drops_bad_rows(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(care_routes, "get_llm", lambda: SeeingLLM())
    response = await client.post("/v1/care/meal", json={"image": JPEG}, headers=bearer(user))
    assert response.status_code == 200
    items = response.json()["items"]
    assert [item["name"] for item in items] == ["Dal tadka", "Roti"]
    assert items[1]["calories"] == 180 and items[0]["sodium"] == 0


async def test_meal_photo_refuses_what_isnt_a_picture(client: AsyncClient, user: dict) -> None:
    response = await client.post("/v1/care/meal", json={"image": "aGVsbG8gd29ybGQ=" * 10}, headers=bearer(user))
    assert response.status_code == 422


async def test_meal_photo_offline_finds_nothing(client: AsyncClient, user: dict) -> None:
    response = await client.post("/v1/care/meal", json={"image": JPEG}, headers=bearer(user))
    assert response.status_code == 200 and response.json()["items"] == []
