"""Reading lab results and prescriptions out of a document's text: the model
when there is one, with rules as the fallback (and the only reader offline)."""

import difflib
import re
from datetime import date, datetime

from pydantic import ValidationError

from app.schemas.documents import Extracted, LabResult, PrescribedItem
from app.services.llm import Message, OfflineLLM, get_llm, parse_json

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

SYSTEM = f"""You read medical documents for the VeyaWell app. You get the OCR text of one {{kind}}.
Return only JSON, with no prose, in exactly this shape:
{{{{"title": str|null, "issuer": str|null, "date": "YYYY-MM-DD"|null, "category": one of {CATEGORIES},
 "results": [{{{{"test": str, "value": number, "unit": str, "low": number|null, "high": number|null}}}}],
 "items": [{{{{"name": str, "strength": str|null, "dose": str|null, "frequency": str|null, "duration_days": int|null, "instructions": str|null}}}}]}}}}
Rules: only copy what is written; never guess values. Lab reports fill "results" (one per test, the reference
range as low/high); prescriptions fill "items" (one per medicine). Use null when something isn't there."""

_number = r"(\d+(?:\.\d+)?)"
_RANGE_LINE = re.compile(
    rf"^\s*(?P<test>[A-Za-z][A-Za-z0-9 ()/%,.\-]{{1,48}}?)\s*[:\-]?\s+{_number}\s*(?P<unit>[A-Za-zµ%/.^0-9]{{0,14}})\s+"
    rf"(?:{_number}\s*(?:-|–|to)\s*{_number}|<\s*{_number}|>\s*{_number})"
)
_DATE = re.compile(r"(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})|(\d{1,2})[ \-]([A-Za-z]{3,9})[ \-,]+(\d{4})")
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
_OCR_FIXES = str.maketrans({"l": "1", "I": "1", "O": "0", "o": "0"})


def _canonical(name: str) -> str:
    def key(value: str) -> str:
        return re.sub(r"[^a-z0-9]", "", value.translate(_OCR_FIXES).lower())

    wanted = key(name)
    by_key = {key(test): test for test in KNOWN_TESTS}
    if wanted in by_key:
        return by_key[wanted]
    close = difflib.get_close_matches(wanted, list(by_key), n=1, cutoff=0.8)
    return by_key[close[0]] if close else name


def _date(text: str) -> date | None:
    match = _DATE.search(text)
    if not match:
        return None
    try:
        if match.group(1):
            day, month, year = int(match.group(1)), int(match.group(2)), int(match.group(3))
            year += 2000 if year < 100 else 0
            return date(year, month, day)
        return datetime.strptime(f"{match.group(4)} {match.group(5)[:3]} {match.group(6)}", "%d %b %Y").date()
    except ValueError:
        return None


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


async def extract(text: str, kind: str) -> Extracted:
    llm = get_llm()
    if not isinstance(llm, OfflineLLM) and text.strip():
        reply = await llm.complete(
            SYSTEM.format(kind="lab report" if kind == "lab_report" else "prescription"),
            [Message("user", text[:24000])],
            max_tokens=4000,
        )
        data = parse_json(reply)
        if data:
            try:
                extracted = Extracted.model_validate({**data, "method": "model"})
                if extracted.category not in CATEGORIES:
                    extracted.category = "general"
                if extracted.results or extracted.items:
                    return extracted
            except ValidationError:
                pass
    return by_rules(text, kind)
