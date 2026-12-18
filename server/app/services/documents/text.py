"""Getting a document's text ready to read, page by page.

A lab report of 20 or 30 pages is mostly the same few lines again and again (the lab's letterhead, the patient
block, the table's column titles, a method under every result) and paragraphs of prose (what each test means, terms
and conditions, risk tables written out). The results themselves are a small part. `clean_pages` keeps the
results: a line that repeats on many pages is kept once, where it first appears, and prose is left out. `chunks`
then cuts what's left into parts the model reads one at a time, on page boundaries, so nothing is cut off.
"""

import math
import re
from collections import Counter

# A line with this many words is prose (a note, a paragraph, a risk table written out), never a result row: a row
# is a test's name, a value, a unit and a range ("eGFR (CKD-EPI) 102.92 ml/min/1.73 sq m Normal Or High: >= 90" is 11).
PROSE_WORDS = 14
# A date on a line ("Collected : 22/Feb/2026", "Report Date : Nov 01, 2025"): such a line is the report's own
# details, however long, never prose.
_DATED = re.compile(
    r"\b\d{1,2}[/\-. ](?:\d{1,2}|[A-Za-z]{3,9})[/\-., ]+\d{2,4}\b|\b[A-Za-z]{3,9}\.? \d{1,2}(?:st|nd|rd|th)?,? \d{4}\b"
    r"|\b\d{4}-\d{1,2}-\d{1,2}\b"
)
# A result row: a name, then its value among the first few words ("LDL Cholesterol 142 mg/dL Optimal: <100 Near
# Optimal: 100-129 ..."). However long its reference range runs on, such a line is a result, never prose. A
# sentence with a number in it ("... following 9 to 12 hours of fasting ...") is mostly plain lowercase words; a
# result row is mostly names, numbers and units, so a line where half the words or more are plain is still prose.
_VALUE_WORD = re.compile(r"[<>]?\d+(?:[.,]\d+)*")
_PLAIN_WORD = re.compile(r"[a-z]+[,.;:]?")
RESULT_WORDS = 8


def starts_with_result(line: str) -> bool:
    words = line.split()
    if sum(1 for word in words if _PLAIN_WORD.fullmatch(word)) * 2 >= len(words):
        return False
    return any(index > 0 and _VALUE_WORD.fullmatch(word) for index, word in enumerate(words[:RESULT_WORDS]))


# The most text in one part the model reads: a few pages of a report.
CHUNK_CHARS = 12_000


def _key(line: str) -> str:
    return re.sub(r"\s+", " ", line.strip()).lower()


def repeats_at(pages: int) -> int:
    """How many pages a line has to be on to count as the report's own furniture (its letterhead, its patient
    block): both pages of two, a third of more (at least three, so a result that happens to be printed twice, in a
    summary and in its table, is never taken for furniture)."""
    return 2 if pages == 2 else max(3, math.ceil(pages / 3))


def clean_pages(pages: list[str], prose: bool = True) -> list[str]:
    """Each page's text without the lines the report repeats on many pages (kept once, on the first page they're
    on, so the patient block and the report's date are still there) and, with `prose`, without paragraphs."""
    lines = [[line.strip() for line in page.splitlines() if line.strip()] for page in pages]
    on_pages = Counter()
    for page in lines:
        on_pages.update({_key(line) for line in page})
    furniture = repeats_at(len(pages))
    seen: set[str] = set()
    cleaned: list[str] = []
    for page in lines:
        kept = []
        for line in page:
            key = _key(line)
            if len(pages) > 1 and on_pages[key] >= furniture and key in seen:
                continue
            if prose and len(line.split()) >= PROSE_WORDS and not _DATED.search(line) and not starts_with_result(line):
                continue
            kept.append(line)
        seen.update(_key(line) for line in page)
        cleaned.append("\n".join(kept))
    return cleaned


def chunks(pages: list[str], limit: int = CHUNK_CHARS) -> list[str]:
    """The pages in parts of at most `limit` characters, each page marked ("[Page 3]") and never split unless one
    page alone is longer than a part (then it's split between lines). Empty pages are skipped."""
    parts: list[str] = []
    current = ""
    for number, page in enumerate(pages, start=1):
        if not page.strip():
            continue
        block = f"[Page {number}]\n{page.strip()}"
        pieces = [block] if len(block) <= limit else _split(block, limit)
        for piece in pieces:
            if current and len(current) + 2 + len(piece) > limit:
                parts.append(current)
                current = ""
            current = f"{current}\n\n{piece}" if current else piece
    if current:
        parts.append(current)
    return parts


def _split(block: str, limit: int) -> list[str]:
    pieces: list[str] = []
    current = ""
    for line in block.splitlines():
        line = line[:limit]
        if current and len(current) + 1 + len(line) > limit:
            pieces.append(current)
            current = ""
        current = f"{current}\n{line}" if current else line
    if current:
        pieces.append(current)
    return pieces
