"""Reading lab results and prescriptions out of a document's text: the model
when there is one, with rules as the fallback (and the only reader offline)."""

import re
from datetime import date, datetime

from pydantic import ValidationError

from app.config import get_settings
from app.schemas.documents import Extracted, LabResult, PrescribedItem
from app.services.llm import LLMError, Message, OfflineLLM, get_llm, parse_json

# The app's DocumentCategory raw values.
CATEGORIES = [
    "general",
    "infection",
    "bloodPressure",
    "heart",
    "diabetes",
    "thyroid",
    "ent",
    "eyes",
    "skin",
    "bones",
    "stomach",
    "mind",
    "womensHealth",
    "dental",
    "allergy",
    "vitamins",
    "imaging",
    "other",
]

SYSTEM = f"""You read medical documents for the Veya Health app. You get the OCR text of one {{kind}}.
Return only JSON, with no prose, in exactly this shape:
{{{{"title": str|null, "issuer": str|null, "date": "YYYY-MM-DD"|null, "category": one of {CATEGORIES},
 "results": [{{{{"test": str, "value": number, "unit": str, "low": number|null, "high": number|null}}}}],
 "items": [{{{{"name": str, "strength": str|null, "dose": str|null, "frequency": str|null, "duration_days": int|null, "instructions": str|null}}}}]}}}}
Rules: only copy what is written; never guess values. Lab reports fill "results" (one per test, the reference
range as low/high); prescriptions fill "items" (one per medicine). Use null when something isn't there.
Copy each test's name and unit as printed. Skip a result whose value isn't a plain number (like "<0.01", "Positive"
or "Nil"). When the range depends on age or sex, use the one for this person if the report marks it, else null.
"date" is the date of the report or prescription (collected, reported or issued), never a date of birth; the text
may come from India (day/month/year) or elsewhere, so read it as the document writes it.
The text may hold several pages, one after another: read them as one document."""

_number = r"(\d+(?:\.\d+)?)"
_RANGE_LINE = re.compile(
    rf"^\s*(?P<test>[A-Za-z][A-Za-z0-9 ()/%,.\-]{{1,48}}?)\s*[:\-]?\s+{_number}\s*(?P<unit>[A-Za-zµ%/.^0-9]{{0,14}})\s+"
    rf"(?:{_number}\s*(?:-|–|to)\s*{_number}|<\s*{_number}|>\s*{_number})"
)
_DATE = re.compile(
    r"(?P<iso>(?P<iy>\d{4})-(?P<im>\d{1,2})-(?P<id>\d{1,2}))"
    r"|(?P<a>\d{1,2})[/\-.](?P<b>\d{1,2})[/\-.](?P<y>\d{4}|\d{2})\b"
    r"|(?P<dd>\d{1,2})(?:st|nd|rd|th)?[ \-]+(?P<dm>[A-Za-z]{3,9})[ \-,.]+(?P<dy>\d{4})"
    r"|(?P<mm>[A-Za-z]{3,9})\.?[ \-]+(?P<md>\d{1,2})(?:st|nd|rd|th)?,?[ \-]+(?P<my>\d{4})"
)
# The word just before a date says what it is: the person's birth, an expiry or a follow-up ("not"), or the
# document's own date ("the"), which wins over any other.
_DATE_WORD = re.compile(
    r"\b(?:(?P<no>birth|dob|d\.o\.b|born|age|expiry|exp|valid|next visit|follow[- ]?up|review)"
    r"|(?P<the>report(?:ed)?|collect(?:ed|ion)|sample|received|registered|issued|date))\b",
    re.IGNORECASE,
)
_DRUG = re.compile(
    r"^\s*(?:\d+[.)]\s*)?(?:tab\.?|tablet|cap\.?|capsule|syp\.?|syrup|inj\.?)?\s*(?P<name>[A-Z][A-Za-z\-]{2,30}(?:\s[A-Z][A-Za-z\-]{2,20})?)\s+"
    r"(?P<strength>\d+(?:\.\d+)?\s?(?:mg|mcg|g|ml|iu|%))\b(?P<rest>.*)$",
    re.IGNORECASE,
)
_FREQ = re.compile(r"\b(once|twice|thrice|daily|od|bd|bid|tds|tid|qid|hs|sos|morning|night|1-0-1|1-1-1|0-0-1|1-0-0)\b", re.IGNORECASE)
_DAYS = re.compile(r"(\d{1,3})\s*(?:days?|d)\b", re.IGNORECASE)

_CATEGORY_WORDS = {
    "diabetes": ["hba1c", "glucose", "insulin", "metformin"],
    "heart": ["ldl", "hdl", "cholesterol", "triglyceride", "atorvastatin", "rosuvastatin"],
    "thyroid": ["tsh", "t3", "t4", "thyroxine", "levothyroxine"],
    "vitamins": ["vitamin", "b12", "folate", "ferritin"],
    "bloodPressure": ["amlodipine", "telmisartan", "losartan", "blood pressure"],
    "infection": ["amoxicillin", "azithromycin", "cefixime", "culture"],
}


# Common test names, so scan errors ("HbAlc", "HbA1C") come back spelled the way the app expects.
KNOWN_TESTS = [
    "HbA1c",
    "Fasting Glucose",
    "Glucose (PP)",
    "Total Cholesterol",
    "LDL Cholesterol",
    "HDL Cholesterol",
    "Triglycerides",
    "TSH",
    "Free T3",
    "Free T4",
    "Vitamin D",
    "Vitamin B12",
    "Ferritin",
    "Haemoglobin",
    "Creatinine",
    "Urea",
    "Uric Acid",
    "ALT (SGPT)",
    "AST (SGOT)",
    "Platelets",
    "WBC",
    "Testosterone",
    "PSA",
]
# Characters a scan mixes up (after lowercasing), folded to one.
_OCR_FIXES = str.maketrans({"l": "1", "i": "1", "|": "1", "!": "1", "o": "0"})


def _fold(value: str) -> str:
    """A test name with the characters a scan mixes up made the same: "HbAlc", "HbA1C" and "HbAlIc" are all
    "hba1c", "Vitamin Bl2" is "vitaminb12"."""
    folded = re.sub(r"[^a-z0-9]", "", value.lower().translate(_OCR_FIXES))
    return re.sub(r"1+", "1", folded)


_KNOWN = {_fold(test): test for test in KNOWN_TESTS}


def _canonical(name: str) -> str:
    """The app's spelling of a known test when `name` is that test misread, and `name` itself otherwise. Strict on
    purpose: a loose match once filed "VLDL Cholesterol" under LDL and "Non-HDL Cholesterol" under HDL. A near miss
    only counts when it's the same length, one letter off (never a digit: T3 isn't T4, B12 isn't B6), and no other
    known test is as close."""
    wanted = _fold(name)
    if wanted in _KNOWN:
        return _KNOWN[wanted]
    if len(wanted) < 5:
        return name
    near = []
    for key, test in _KNOWN.items():
        if len(key) != len(wanted):
            continue
        diffs = [(a, b) for a, b in zip(key, wanted, strict=True) if a != b]
        if len(diffs) == 1 and not any(c.isdigit() for c in diffs[0]):
            near.append(test)
    return near[0] if len(near) == 1 else name


def _parse(match: re.Match[str]) -> date | None:
    """One date match as a date. Numbers are day/month (India) unless that can't be right and month/day can (US):
    "12/08/2026" is 12 August, "08/25/2026" is 25 August."""
    try:
        if match.group("iso"):
            return date(int(match.group("iy")), int(match.group("im")), int(match.group("id")))
        if match.group("a"):
            first, second, year = int(match.group("a")), int(match.group("b")), int(match.group("y"))
            year += 2000 if year < 100 else 0
            if second <= 12:
                return date(year, second, first)
            return date(year, first, second)
        if match.group("dd"):
            day, month, year = match.group("dd"), match.group("dm"), match.group("dy")
        else:
            day, month, year = match.group("md"), match.group("mm"), match.group("my")
        return datetime.strptime(f"{day} {month[:3]} {year}", "%d %b %Y").date()
    except ValueError:
        return None


def _date(text: str, today: date | None = None) -> date | None:
    """The document's date: the first one named as such ("Reported on", "Date:"), else the first plausible one.
    Skips dates of birth, expiries and follow-ups, and anything in the future or before 1950."""
    latest = today or date.today()
    named: list[date] = []
    others: list[date] = []
    for line in text.splitlines():
        start = 0
        for match in _DATE.finditer(line):
            words = list(_DATE_WORD.finditer(line, start, match.start()))
            start = match.end()
            value = _parse(match)
            if value is None or not date(1950, 1, 1) <= value <= latest:
                continue
            word = words[-1] if words else None
            if word is not None and word.group("no"):
                continue
            (named if word is not None and word.group("the") else others).append(value)
    return (named or others or [None])[0]


def _category(text: str) -> str:
    lowered = text.lower().replace("hbalc", "hba1c").replace("hbalic", "hba1c")
    scores = {category: sum(lowered.count(word) for word in words) for category, words in _CATEGORY_WORDS.items()}
    best = max(scores, key=lambda key: scores[key])
    return best if scores[best] > 0 else "general"


def by_rules(text: str, kind: str) -> Extracted:
    lines = [line for line in text.splitlines() if line.strip()]
    title = next((line.strip() for line in lines[:6] if len(line.strip()) > 4), None)
    extracted = Extracted(title=title, date=_date(text), category=_category(text), method="rules")
    if kind == "lab_report":
        seen: set[str] = set()
        for line in lines:
            match = _RANGE_LINE.match(line)
            if not match:
                continue
            groups = match.groups()
            test = _canonical(match.group("test").strip(" :-"))
            if test.lower() in seen:
                continue
            seen.add(test.lower())
            value = float(groups[1])
            low = float(groups[3]) if groups[3] else None
            high = float(groups[4]) if groups[4] else (float(groups[5]) if groups[5] else None)
            if groups[6]:
                low = float(groups[6])
            extracted.results.append(LabResult(test=test, value=value, unit=match.group("unit") or "", low=low, high=high))
    else:
        for line in lines:
            match = _DRUG.match(line)
            if not match:
                continue
            rest = match.group("rest")
            frequency = _FREQ.search(rest)
            days = _DAYS.search(rest)
            extracted.items.append(
                PrescribedItem(
                    name=match.group("name").strip().title(),
                    strength=match.group("strength").replace(" ", ""),
                    frequency=frequency.group(0) if frequency else None,
                    duration_days=int(days.group(1)) if days else None,
                    instructions=rest.strip() or None,
                )
            )
    return extracted


# The most text the model is given: past this the rest isn't read by the model, and the result says so.
MODEL_TEXT_LIMIT = 24_000


async def extract(text: str, kind: str, use_model: bool = True) -> Extracted:
    """Read by the model when there is one, FEATURE_DOCUMENT_READING is on and `use_model` (the person isn't past
    today's cap); by rules otherwise, and whenever the model fails or declines."""
    llm = get_llm()
    if use_model and get_settings().feature_document_reading and not isinstance(llm, OfflineLLM) and text.strip():
        try:
            reply = await llm.complete(
                SYSTEM.format(kind="lab report" if kind == "lab_report" else "prescription"),
                [Message("user", text[:MODEL_TEXT_LIMIT])],
                max_tokens=4000,
            )
        except LLMError:
            reply = ""
        data = parse_json(reply)
        if data:
            try:
                extracted = Extracted.model_validate({**data, "method": "model", "notes": [], "duplicate_of": None})
            except ValidationError:
                extracted = None
            if extracted is not None and (extracted.results or extracted.items):
                if extracted.category not in CATEGORIES:
                    extracted.category = "general"
                for result in extracted.results:
                    result.test = _canonical(result.test)
                # A date the model got wrong (a birth date, or one in the future): the rules' pick instead.
                if extracted.date is None or not date(1950, 1, 1) <= extracted.date <= date.today():
                    extracted.date = _date(text)
                if len(text) > MODEL_TEXT_LIMIT:
                    extracted.notes.append("This document is long: only its first part was read.")
                return extracted
    return by_rules(text, kind)
