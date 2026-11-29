"""Care+ on the server: grounded, careful answers, with safety first. A message
about self-harm never goes to the model: it gets a fixed, warm reply with help
lines. Signs of a medical emergency get "get help now" before anything else."""

import base64
import binascii
import re

from app.schemas.care import AskRequest, HelpLine, IdeasRequest, MealItem, MealRequest, Safety, TakeRequest
from app.services.llm import LLM, Message, OfflineLLM, parse_json

SYSTEM = """You are Care+, the health companion inside the VeyaWell app. You talk with one person about their own health.

How you answer:
- Warm, calm and plain-spoken, like a knowledgeable friend. Short: under 160 words, a few short paragraphs or a short list. No headings.
- Ground every answer in their Health Profile below (records, notes, medicines, lab results, logs, profile) when it's relevant, and say which records you used ("your LDL in August", "your note from Tuesday").
- General information, never a diagnosis. Say what it could be, what usually helps, and when to see a doctor.
- Never tell them to start, stop, skip or change a medicine or dose; suggest asking their doctor or pharmacist.
- If anything sounds urgent (chest pain, trouble breathing, signs of stroke, severe bleeding, a high fever in a baby, thoughts of self-harm), say clearly to get medical help now.
- If you don't know, say so. Don't invent records or numbers."""

CRISIS = re.compile(
    r"\b(suicid\w*|kill (?:my ?self|me)|end (?:my|it all)|(?:want|going) to die|don'?t want to (?:live|be alive|be here)|"
    r"better off dead|self[- ]?harm|hurt(?:ing)? myself|cut(?:ting)? myself|overdose|no reason to live|"
    r"marna chahta|marna chahti|jeena nahi)\b",
    re.IGNORECASE,
)
URGENT = re.compile(
    r"\b(chest pain|crushing chest|can'?t breathe|cannot breathe|struggling to breathe|face (?:is )?drooping|slurred speech|"
    r"passed out|fainted|unconscious|seizure|severe bleeding|bleeding heavily|blue lips|anaphyla\w*|throat (?:is )?closing)\b",
    re.IGNORECASE,
)

CRISIS_REPLY = (
    "I'm really glad you told me, and I'm sorry you're carrying this. You deserve support right now, from a person. "
    "Please call one of the numbers below: it's free and confidential, and they're there for exactly this. If you're in "
    "danger right now, call emergency services or go to the nearest emergency department. If you can, tell someone you "
    "trust and stay with them. I'm here to talk too, but please reach out to a person first."
)
URGENT_NOTE = "This could be urgent. If it's happening now, call emergency services or get to an emergency department straight away."


def help_lines(region: str | None) -> list[HelpLine]:
    match (region or "IN").upper():
        case "IN":
            return [
                HelpLine(name="Tele-MANAS", number="14416", detail="Free, 24/7, in 20 languages"),
                HelpLine(name="Emergency", number="112"),
            ]
        case "US" | "CA":
            return [HelpLine(name="988 Lifeline", number="988", detail="Call or text, 24/7"), HelpLine(name="Emergency", number="911")]
        case "GB" | "IE":
            return [HelpLine(name="Samaritans", number="116 123", detail="Free, 24/7"), HelpLine(name="Emergency", number="999")]
        case "AU":
            return [HelpLine(name="Lifeline", number="13 11 14", detail="24/7"), HelpLine(name="Emergency", number="000")]
        case _:
            return [HelpLine(name="Emergency", number="112", detail="Your local emergency number")]


def screen(request: AskRequest) -> Safety:
    text = request.question
    if CRISIS.search(text):
        return Safety(crisis=True, message=CRISIS_REPLY, lines=help_lines(request.region))
    if URGENT.search(text):
        return Safety(urgent=True, message=URGENT_NOTE, lines=help_lines(request.region)[-1:])
    return Safety()


def _context(profile: str | None, topic_title: str | None, topic_summary: str | None) -> str:
    parts = [SYSTEM]
    if topic_title:
        parts.append(f"This chat is about: {topic_title}\n{topic_summary or ''}".strip())
    parts.append(
        f"Their Health Profile:\n{profile.strip()}"
        if profile and profile.strip()
        else "They haven't shared a Health Profile; answer generally."
    )
    return "\n\n".join(parts)


def conversation(request: AskRequest) -> tuple[str, list[Message]]:
    system = _context(request.profile, request.topic.title if request.topic else None, request.topic.summary if request.topic else None)
    messages = [Message("assistant" if turn.role == "care" else "user", turn.text) for turn in request.history if turn.text.strip()]
    # The API wants turns to alternate, starting with the person.
    while messages and messages[0].role == "assistant":
        messages.pop(0)
    merged: list[Message] = []
    for message in [*messages, Message("user", request.question)]:
        if merged and merged[-1].role == message.role:
            merged[-1] = Message(message.role, merged[-1].text + "\n\n" + message.text)
        else:
            merged.append(message)
    return system, merged


async def take(llm: LLM, request: TakeRequest) -> str:
    system = _context(request.profile, request.topic.title, request.topic.summary)
    prompt = "Give your take on this in 2 or 3 short sentences: what it means for them and one thing worth doing. No greeting."
    return await llm.complete(system, [Message("user", prompt)], max_tokens=300)


async def ideas(llm: LLM, request: IdeasRequest) -> list[str]:
    if isinstance(llm, OfflineLLM):
        return []
    what = {
        "goals": "personal health goals (specific, measurable, kind, one sentence each)",
        "checks": 'checks: alerts or reminders, each starting "Alert me if" or "Remind me to"',
        "challenges": "daily habit challenges, each a short title of 2 to 5 words in Title Case",
    }[request.kind]
    area = f' for the area "{request.area}"' if request.area else ""
    system = _context(request.profile, None, None) + '\n\nReturn only JSON: {"ideas": [string, ...]}'
    reply = await llm.complete(system, [Message("user", f"Suggest {request.count} {what}{area}, fitted to their records.")], max_tokens=600)
    found = parse_json(reply).get("ideas", [])
    return [str(idea).strip() for idea in found if str(idea).strip()][: request.count]


MEAL_SYSTEM = """You read photos of meals for the VeyaWell app's food log, often Indian home food.
List each separate food or drink you can see, with your best estimate of the portion in grams (as served, cooked)
and what that portion contains. Use everyday names ("dal tadka", "roti", "jeera rice", "paneer butter masala",
"chicken curry", "salad"). Count rotis, idlis, eggs and the like, and give their total grams. Include visible oil,
ghee or butter in the dish's numbers. If it isn't food, or you can't tell, return no items. Be realistic, not generous.
Return only JSON: {"items": [{"name": str, "grams": number, "calories": number, "protein": number, "carbs": number,
"fat": number, "fibre": number, "sugar": number, "sodium": number (mg), "sat_fat": number}]}"""


def image_ok(request: MealRequest) -> bool:
    """A real picture, under 6 MB once decoded."""
    try:
        data = base64.b64decode(request.image, validate=True)
    except (binascii.Error, ValueError):
        return False
    if len(data) > 6_000_000:
        return False
    return data[:3] == b"\xff\xd8\xff" or data[:8] == b"\x89PNG\r\n\x1a\n"


async def meal(llm: LLM, request: MealRequest) -> list[MealItem]:
    """The foods in a meal photo, each with its portion and nutrients. The photo isn't stored."""
    reply = await llm.see(MEAL_SYSTEM, "What's on this plate? Return the JSON.", request.image, request.media_type)
    found = parse_json(reply).get("items", [])
    items: list[MealItem] = []
    for raw in found if isinstance(found, list) else []:
        if not isinstance(raw, dict):
            continue
        try:
            item = MealItem(**{key: raw[key] for key in MealItem.model_fields if key in raw})
        except (ValueError, TypeError):
            continue
        if item.name.strip() and item.grams > 0:
            items.append(item)
    return items[:12]
