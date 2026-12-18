"""Reading lab results and prescriptions out of a document: the model when there is one, with rules as the fallback
(and the only reader offline).

Lab reports are mostly printed and often long: their text (each PDF page's own, or OCR) is cleaned of what every page
repeats, then read in parts and merged (`read_lab`), so a 30-page report is read whole. Prescriptions are often
handwritten, which OCR misreads: the model looks at the pages themselves (`read_prescription`) and marks what it
couldn't read with confidence, for the person to check."""

import asyncio
import base64
import io
import logging
import re
from datetime import date, datetime

import pypdfium2 as pdfium
from PIL import Image, ImageOps
from pydantic import ValidationError

from app.config import get_settings
from app.schemas.documents import Extracted, LabFinding, LabResult, PrescribedItem
from app.services.documents.text import CHUNK_CHARS, chunks, clean_pages
from app.services.llm import LLMError, Message, OfflineLLM, get_llm, parse_json

log = logging.getLogger(__name__)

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

_JSON_RULES = f"""Return only JSON, with no prose, in exactly this shape:
{{{{"title": str|null, "issuer": str|null, "date": "YYYY-MM-DD"|null, "category": one of {CATEGORIES},
 "results": [{{{{"test": str, "value": number, "unit": str, "low": number|null, "high": number|null}}}}],
 "findings": [{{{{"test": str, "result": str, "expected": str|null}}}}],
 "items": [{{{{"name": str, "strength": str|null, "dose": str|null, "frequency": str|null, "duration_days": int|null, "instructions": str|null, "unsure": bool, "unclear": str|null}}}}]}}}}
"date" is the date of the report or prescription (collected, reported or issued), never a date of birth; it may come
from India (day/month/year) or elsewhere, so read it as the document writes it. Use null when something isn't there."""

SYSTEM = (
    "You read medical documents for the Veya Health app. You get the text of one {kind}"
    " (or one part of a long one: then read only that part).\n"
    + _JSON_RULES
    + """
Rules: only copy what is written; never guess values. Lab reports fill "results" and "findings"; prescriptions fill
"items" (one per medicine; "unsure" true when a word is unreadable, with what in "unclear").
"results": one per test whose result is a plain number, with the reference range as low/high ("up to 40" is high 40,
"< 5.7" is high 5.7, "> 40" is low 40). Copy each test's name and unit as printed. When the range depends on age or
sex, use the one for this person if the report marks it, else null.
"findings": tests whose result is a word or a sign, not a plain number ("Non reactive", "Negative", "Absent",
"Pale yellow", "1-2 /hpf", "<0.01"), with the expected or normal result in "expected" when it's printed.
Take results only from the report's own result rows. Leave out summary pages that repeat results, health
advisories, interpretation notes, and reference or risk tables (rows like "Borderline High 200-239" or
"Prediabetes 5.7 - 6.4" are not results). Pages are marked "[Page N]"."""
)

PRESCRIPTION_SYSTEM = (
    "You read a doctor's prescription for the Veya Health app from pictures of its pages. It is often handwritten.\n"
    + _JSON_RULES
    + """
Rules: fill "items" only, one per medicine or treatment (tablets, syrups, drops, creams, inhalers, injections); leave
"results" and "findings" empty. Leave out diagnoses, tests ordered, advice, and the clinic's own details.
Copy only what is written. Never guess. When you can't read part of a medicine (its name, strength, dose or how
often) with confidence, still list it with your best reading, set "unsure" true and say briefly in "unclear" what
you couldn't read ("the strength", "the second half of the name"). Otherwise "unsure" is false.
Keep doctors' shorthand as written in "frequency" ("1-0-1", "OD", "BD", "TDS", "HS", "SOS", "AC", "PC").
"duration_days" only when a length is written ("x 5 days", "for 1 week" is 7, "1 month" is 30), else null.
The OCR text that comes with the pictures may help with printed parts (the letterhead, typed lines), but it is
often wrong on handwriting: trust the pictures."""
)

_number = r"(\d+(?:\.\d+)?)"
# A test, its value, a unit and the range on one line ("Hemoglobin 16.5 g/dL 13.0 - 17.0", "SGPT/ALT 42.2 U/L up to
# 41", "Glucose Fasting 77.7 mg/dL 70 - <100").
_RANGE = rf"(?:{_number}\s*(?:-|–|to)\s*<?\s*{_number}|(?:<|up\s*to|upto|less\s*than)\s*=?\s*{_number}|(?:>|more\s*than)\s*=?\s*{_number})"
_RANGE_LINE = re.compile(
    rf"^\s*(?P<test>[A-Za-z][A-Za-z0-9 ()/%,.\-]{{1,48}}?)\s*[:\-]?\s+{_number}\s*(?P<unit>[A-Za-zµ%/.^0-9]{{0,14}})\s+{_RANGE}",
    re.IGNORECASE,
)
# The same with the test's name on a line of its own above (how some labs' PDFs and many scans come out):
# "Hemoglobin" / "Cyanide free spectrophotometry" / "16.5 g/dL 13.0 - 17.0".
_VALUE_LINE = re.compile(rf"^\s*{_number}\s*(?P<unit>[A-Za-zµ%/.^0-9]{{0,14}})\s+{_RANGE}", re.IGNORECASE)
# Words of the methods printed under or beside a test's name ("Calculated", "ECLIA", "Kinetic Alkaline Picrate"):
# such a line is never the test's name.
_METHOD = re.compile(
    r"\b(calculated|enzymatic|eclia|clia|cmia|hplc|ifcc|diazo|biuret|impedance|cytometry|spectrophotometr\w*|kinetic|"
    r"uricase|urease|ise|ferrozine|colorimetric|oxidase|peroxidase|westergren|hexokinase|chod|pod|gpo|bcg|molybdate|"
    r"bapta|immunochromatographic|immunoturbidimetr\w*|turbidimetr\w*|nephelometr\w*|photometr\w*|method|"
    r"reaction|indicator|exchange|test|picrate|microscopy|electrophoresis|elisa)\b",
    re.IGNORECASE,
)
# A result in words, and what's expected beside it: "HEPATITIS B SURFACE ANTIGEN (HBsAg) NON REACTIVE NON REACTIVE",
# "Urine Glucose (sugar) Negative - Negative", "Red blood Cells Absent /hpf Absent".
_WORD = (
    r"(?:non[- ]?reactive|reactive|negative|positive|absent|present|nil|normal|trace|not\s+detected|detected|"
    r"clear|turbid|pale\s+yellow|straw|yellow|amber)"
)
_FINDING_LINE = re.compile(
    rf"^\s*(?P<test>[A-Za-z][A-Za-z0-9 ()/%,.\-]{{1,60}}?)\s+(?P<result>{_WORD})"
    rf"(?:\s*(?:-|/hpf|/lpf)?\s*(?P<expected>{_WORD}))?\s*$",
    re.IGNORECASE,
)
_DATE = re.compile(
    r"(?P<iso>(?P<iy>\d{4})-(?P<im>\d{1,2})-(?P<id>\d{1,2}))"
    r"|(?P<a>\d{1,2})[/\-.](?P<b>\d{1,2})[/\-.](?P<y>\d{4}|\d{2})\b"
    r"|(?P<dd>\d{1,2})(?:st|nd|rd|th)?[ \-/]+(?P<dm>[A-Za-z]{3,9})[ \-,./]+(?P<dy>\d{4})"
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


# Letters a scan takes for one another. A near miss counts only when the one letter that differs is such a pair:
# "Ferritim" is Ferritin, but "Vitamin E" is not a misread "Vitamin D", nor "HbA1b" a misread "HbA1c".
_LOOKALIKE = {frozenset(pair) for pair in ("mn", "ce", "uv", "hb", "ft", "gq", "rn", "vy", "ec")}
# Real tests whose names fold to a known test's ("IDL" reads like "LDL" once I and L are one): never renamed.
_OWN_NAMES = {"idlcholesterol"}


def _canonical(name: str) -> str:
    """The app's spelling of a known test when `name` is that test misread, and `name` itself otherwise. Strict on
    purpose: a loose match once filed "VLDL Cholesterol" under LDL and "Non-HDL Cholesterol" under HDL. A near miss
    only counts when it's the same length, one letter off (never a digit: T3 isn't T4, B12 isn't B6), and no other
    known test is as close."""
    if re.sub(r"[^a-z0-9]", "", name.lower()) in _OWN_NAMES:
        return name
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
        if len(diffs) == 1 and not any(c.isdigit() for c in diffs[0]) and frozenset(diffs[0]) in _LOOKALIKE:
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
    # Named dates first. Otherwise the latest one: a date of birth printed without its label is the earliest on
    # the page, never the report's own date.
    if named:
        return named[0]
    return max(others) if others else None


def _category(text: str) -> str:
    lowered = text.lower().replace("hbalc", "hba1c").replace("hbalic", "hba1c")
    scores = {category: sum(lowered.count(word) for word in words) for category, words in _CATEGORY_WORDS.items()}
    best = max(scores, key=lambda key: scores[key])
    return best if scores[best] > 0 else "general"


def _range(groups: tuple) -> tuple[float | None, float | None]:
    """Low and high from `_RANGE`'s groups: "a - b", "< b" / "up to b", or "> a"."""
    a, b, below, above = groups
    if a is not None:
        return float(a), float(b)
    if below is not None:
        return None, float(below)
    if above is not None:
        return float(above), None
    return None, None


def _name_above(lines: list[str], index: int) -> str | None:
    """The test's name for a value on a line of its own: the nearest line above that isn't a method, a number or
    another result (two lines up at most)."""
    for back in (1, 2):
        if index - back < 0:
            return None
        line = lines[index - back].strip()
        if _RANGE_LINE.match(line) or _VALUE_LINE.match(line) or _FINDING_LINE.match(line):
            return None
        if _METHOD.search(line) or not re.search(r"[A-Za-z]{2}", line) or len(line) > 60:
            continue
        return line.strip(" :-")
    return None


_GROUPED = re.compile(r"(?<=\d),(?=\d{2,3}(?!\d))")


def _lab_by_rules(lines: list[str], extracted: Extracted) -> None:
    """Result rows and findings, each test once. As `merge` has it: a test printed again in another unit is a result
    of its own; printed again in the same unit, the first is kept, and a second value that's really different (not
    a rounded copy) is named in a note, so the person checks it against the report."""
    seen: set[str] = set()
    kept: dict[tuple[str, str], float] = {}
    differing: list[str] = []
    # "1,50,000" and "7,500" as plain numbers, so a count written the Indian way is still a result row.
    lines = [_GROUPED.sub("", line) for line in lines]
    for index, line in enumerate(lines):
        test: str | None = None
        if match := _RANGE_LINE.match(line):
            test, value, unit = match.group("test").strip(" :-"), float(match.group(2)), match.group("unit") or ""
            low, high = _range(match.groups()[3:7])
        elif match := _VALUE_LINE.match(line):
            test = _name_above(lines, index)
            value, unit = float(match.group(1)), match.group("unit") or ""
            low, high = _range(match.groups()[2:6])
        if test is not None:
            test = _canonical(test)
            name, key = test.lower(), _unit_key(unit)
            twin = next(((n, u) for n, u in kept if n == name and (u == key or not u or not key)), None)
            if twin is None:
                kept[(name, key)] = value
                seen.add(name)
                extracted.results.append(LabResult(test=test, value=value, unit=unit, low=low, high=high))
            elif abs(kept[twin] - value) > max(1.0, 0.02 * abs(kept[twin])) and test not in differing:
                differing.append(test)
            continue
        if match := _FINDING_LINE.match(line):
            name = match.group("test").strip(" :-")
            if _METHOD.search(name) or name.lower() in seen:
                continue
            seen.add(name.lower())
            expected = match.group("expected")
            extracted.findings.append(
                LabFinding(test=name, result=_tidy(match.group("result")), expected=_tidy(expected) if expected else None)
            )
    if differing:
        names = ", ".join(differing[:5])
        extracted.notes.append(
            f"{names} {'is' if len(differing) == 1 else 'are'} printed more than once with different values: the first was kept. "
            "Check against the report."
        )


def _tidy(word: str) -> str:
    """ "NON REACTIVE" as "Non reactive"."""
    word = re.sub(r"\s+", " ", word.strip())
    return word[:1].upper() + word[1:].lower()


# Doctors' shorthand for how often, in everyday words.
_SHORTHAND = {
    "od": "once a day",
    "qd": "once a day",
    "bd": "twice a day",
    "bid": "twice a day",
    "tds": "three times a day",
    "tid": "three times a day",
    "qid": "four times a day",
    "hs": "at bedtime",
    "sos": "only when needed",
    "prn": "only when needed",
    "stat": "at once",
    "ac": "before food",
    "pc": "after food",
    "qw": "once a week",
}
_TIMES = re.compile(r"^\s*(\d(?:\.\d)?|½)\s*-\s*(\d(?:\.\d)?|½)\s*-\s*(\d(?:\.\d)?|½)\s*$")


def plain_frequency(frequency: str | None) -> str | None:
    """Shorthand said plainly, with the shorthand kept: "BD" is "twice a day (BD)", "1-0-1" is "morning and night
    (1-0-1)". Anything else as it is."""
    if not frequency:
        return frequency
    written = frequency.strip()
    words = [w for w in re.split(r"[\s.,/]+", written.lower()) if w]
    if words and all(w in _SHORTHAND for w in words):
        return f"{', '.join(dict.fromkeys(_SHORTHAND[w] for w in words))} ({written})"
    if times := _TIMES.match(written):
        doses = [t for t in times.groups()]
        names = ["morning", "afternoon", "night"]
        taken = [(name, dose) for name, dose in zip(names, doses, strict=True) if dose not in {"0", "0.0"}]
        if not taken:
            return written
        if all(dose == "1" for _, dose in taken):
            said = " and ".join(name for name, _ in taken) if len(taken) < 3 else "morning, afternoon and night"
        else:
            said = ", ".join(f"{dose} {name}" for name, dose in taken)
        return f"{said} ({written})"
    return written


def by_rules(text: str, kind: str) -> Extracted:
    lines = [line for line in text.splitlines() if line.strip()]
    title = next((line.strip() for line in lines[:6] if len(line.strip()) > 4 and not line.startswith("[Page")), None)
    extracted = Extracted(title=title, date=_date(text), category=_category(text), method="rules")
    if kind == "lab_report":
        _lab_by_rules(lines, extracted)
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


# The most text the model is given in one call: past this a document is read in parts (`text.chunks`).
MODEL_TEXT_LIMIT = CHUNK_CHARS
# Parts read at once, so a 40-page report is read in well under the worker's three minutes.
PARALLEL = 3
# Pages of a prescription shown to the model as pictures.
VISION_PAGES = 6


def _model_on(use_model: bool) -> bool:
    return use_model and get_settings().feature_document_reading and not isinstance(get_llm(), OfflineLLM)


def _rows(data: dict, key: str, model: type) -> list:
    """Each row the model wrote that's valid, the others left out (one odd row never loses the rest)."""
    rows = []
    for row in data.get(key) or []:
        if not isinstance(row, dict):
            continue
        try:
            rows.append(model.model_validate(row))
        except ValidationError:
            continue
    return rows


def _from_model(data: dict, method: str) -> Extracted | None:
    """What the model returned, as an `Extracted`, or None when it found nothing."""
    if not data:
        return None
    raw_date = data.get("date")
    try:
        day = date.fromisoformat(raw_date) if isinstance(raw_date, str) else None
    except ValueError:
        day = None
    category = data.get("category")
    extracted = Extracted(
        title=str(data["title"])[:200] if data.get("title") else None,
        issuer=str(data["issuer"])[:200] if data.get("issuer") else None,
        date=day,
        category=category if category in CATEGORIES else "general",
        results=_rows(data, "results", LabResult),
        findings=_rows(data, "findings", LabFinding),
        items=_rows(data, "items", PrescribedItem),
        method=method,
    )
    for result in extracted.results:
        result.test = _canonical(result.test)
    return extracted if (extracted.results or extracted.findings or extracted.items) else None


async def _read_part(part: str, kind: str, number: int, of: int, gate: asyncio.Semaphore) -> Extracted | None:
    name = "lab report" if kind == "lab_report" else "prescription"
    lead = f"Part {number} of {of} of one {name}.\n\n" if of > 1 else ""
    async with gate:
        try:
            reply = await get_llm().complete(SYSTEM.format(kind=name), [Message("user", lead + part)], max_tokens=4000)
        except LLMError:
            return None
    return _from_model(parse_json(reply), "model")


def _fold_key(name: str) -> str:
    return _fold(_canonical(name))


def _unit_key(unit: str) -> str:
    """A unit as compared: "mg/dL" and "mg/dl" are one, "%" and "10^3/µl" aren't."""
    return re.sub(r"\s+", "", unit.lower())


def merge(parts: list[Extracted]) -> Extracted:
    """The parts of one document as one: the first title, lab, date and category found; every result once.
    A test printed twice (in a summary page and in its table) is kept once, with the fuller of the two (its unit
    and range); the same test with another unit (Neutrophils as % and as a count) is a result of its own."""
    merged = Extracted(method=parts[0].method if parts else "rules")
    by_test: dict[tuple[str, str], int] = {}
    for part in parts:
        merged.title = merged.title or part.title
        merged.issuer = merged.issuer or part.issuer
        merged.date = merged.date or part.date
        if merged.category == "general" and part.category != "general":
            merged.category = part.category
        for result in part.results:
            name = _fold_key(result.test)
            unit = _unit_key(result.unit)
            twin = next(
                (index for (test, u), index in by_test.items() if test == name and (u == unit or not u or not unit)),
                None,
            )
            if twin is None:
                by_test[(name, unit)] = len(merged.results)
                merged.results.append(result)
                continue
            kept = merged.results[twin]
            if abs(kept.value - result.value) > 1e-9:
                continue
            # The same value: fill in what the first copy didn't have.
            kept.unit = kept.unit or result.unit
            kept.low = kept.low if kept.low is not None else result.low
            kept.high = kept.high if kept.high is not None else result.high
            by_test[(name, _unit_key(kept.unit))] = twin
        known = {_fold(f.test) for f in merged.findings} | {test for test, _ in by_test}
        for finding in part.findings:
            if _fold(finding.test) not in known:
                known.add(_fold(finding.test))
                merged.findings.append(finding)
        merged.items += part.items
    return merged


async def read_lab(pages: list[str], use_model: bool = True) -> Extracted:
    """A lab report of any length: its pages cleaned (`text.clean_pages`), cut into parts on page boundaries, each
    part read by the model (a few at once) and the parts merged. A part the model can't read is read by rules, and
    the result says so; with no model (or past today's cap) the whole report is read by rules."""
    cleaned = clean_pages(pages)
    parts = chunks(cleaned)
    if not parts:
        return Extracted(method="rules")
    whole = "\n\n".join(parts)
    if not _model_on(use_model):
        return by_rules(whole, "lab_report")
    gate = asyncio.Semaphore(PARALLEL)
    read = await asyncio.gather(*(_read_part(part, "lab_report", n, len(parts), gate) for n, part in enumerate(parts, 1)))
    if not any(read):
        return by_rules(whole, "lab_report")
    by_parts = [reading or by_rules(part, "lab_report") for reading, part in zip(read, parts, strict=True)]
    merged = merge(by_parts)
    merged.method = "model"
    if not all(read):
        merged.notes.append("Part of this report was read by simpler rules: check its values against the report.")
    _fix_date(merged, whole)
    return merged


def _fix_date(extracted: Extracted, text: str) -> None:
    # A date the model got wrong (a birth date, or one in the future): the rules' pick instead.
    if extracted.date is None or not date(1950, 1, 1) <= extracted.date <= date.today():
        extracted.date = _date(text)


def _picture(data: bytes, content_type: str) -> list[tuple[str, str]]:
    """A page (or a PDF's pages) as JPEGs the model can see: upright, at most 1568 pixels on the long side."""
    images: list[Image.Image] = []
    if content_type == "application/pdf":
        pdf = pdfium.PdfDocument(data)
        images = [pdf[index].render(scale=2).to_pil() for index in range(min(len(pdf), VISION_PAGES))]
    else:
        with Image.open(io.BytesIO(data)) as image:
            images = [ImageOps.exif_transpose(image).convert("RGB")]
    pictures = []
    for image in images:
        image = image.convert("RGB")
        image.thumbnail((1568, 1568))
        buffer = io.BytesIO()
        image.save(buffer, "JPEG", quality=85)
        pictures.append((base64.b64encode(buffer.getvalue()).decode(), "image/jpeg"))
    return pictures


async def read_prescription(files: list[tuple[bytes, str]], text: str, use_model: bool = True) -> Extracted:
    """A prescription, usually handwritten: the model looks at the pages themselves (OCR alone misreads handwriting),
    with the OCR text beside them for printed parts. If it can't, the text is read as before (model, then rules).
    Each medicine it couldn't read with confidence comes back `unsure`, and shorthand ("BD", "1-0-1") is said plainly."""
    extracted: Extracted | None = None
    if _model_on(use_model) and files:
        pictures: list[tuple[str, str]] = []
        for data, content_type in files:
            if len(pictures) >= VISION_PAGES:
                break
            try:
                pictures += await asyncio.to_thread(_picture, data, content_type)
            except Exception:
                # A page that won't open as a picture: the others are still looked at (and its text still read).
                log.warning("couldn't turn a prescription page into a picture", exc_info=True)
        more = len(pictures) > VISION_PAGES or len(files) > VISION_PAGES
        pictures = pictures[:VISION_PAGES]
        if pictures:
            prompt = "The prescription's pages are above. Return the JSON."
            if text.strip():
                prompt += f"\n\nOCR text of the pages (may be wrong on handwriting):\n{text[:MODEL_TEXT_LIMIT]}"
            try:
                reply = await get_llm().see_pages(PRESCRIPTION_SYSTEM.format(), prompt, pictures, max_tokens=4000)
                extracted = _from_model(parse_json(reply), "vision")
                if extracted is not None and more:
                    extracted.notes.append(f"Only the first {VISION_PAGES} pages were looked at.")
            except LLMError:
                extracted = None
    if extracted is None:
        extracted = await extract(text, "prescription", use_model=use_model)
    for item in extracted.items:
        item.frequency = plain_frequency(item.frequency)
        if not item.unsure:
            item.unclear = None
    if extracted.method == "vision":
        _fix_date(extracted, text)
    return extracted


async def extract(text: str, kind: str, use_model: bool = True) -> Extracted:
    """One document's text, read by the model when there is one, FEATURE_DOCUMENT_READING is on and `use_model` (the
    person isn't past today's cap); by rules otherwise, and whenever the model fails or declines. A lab report's text
    is read in parts (`read_lab`)."""
    if kind == "lab_report":
        return await read_lab([text], use_model=use_model)
    if _model_on(use_model) and text.strip():
        reading = await _read_part(text[:MODEL_TEXT_LIMIT], kind, 1, 1, asyncio.Semaphore(1))
        if reading is not None:
            _fix_date(reading, text)
            if len(text) > MODEL_TEXT_LIMIT:
                reading.notes.append("This document is long: only its first part was read.")
            return reading
    return by_rules(text, kind)
