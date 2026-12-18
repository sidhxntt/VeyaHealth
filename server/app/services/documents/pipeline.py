"""Reading one uploaded document: claim it, decrypt its pages, read their text together, extract, save.

A document of several pages is read as one (a lab report in parts, however long; a prescription from its pages'
pictures) and the result goes on its first page's row. Reading is claimed first (`reading_since`), so a second job for the same document (the wait for its
pages ending just as the last page arrives, or the stuck-document sweep) does nothing. A document deleted while
it's being read is left deleted. Reading by the model counts against the person's daily cap; past it, documents
are still read, by rules only.
"""

import asyncio
import logging
import re
import time
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import func, or_, select, update

from app.config import get_settings
from app.db import SessionLocal
from app.models import Document, DocumentStatus
from app.observability import metrics
from app.schemas.documents import Extracted
from app.services import jobs, storage, usage
from app.services.documents.extract import read_lab, read_prescription
from app.services.documents.ocr import MAX_PAGES, read_text
from app.services.llm import metering
from app.services.push import Push

log = logging.getLogger(__name__)

# A reading started longer ago than this has died with its worker (jobs time out after 3 minutes).
STALE = timedelta(minutes=10)
# Readings started this many times without finishing are given up on by the sweep.
MAX_ATTEMPTS = 3

UNREADABLE = "Couldn't read this document. Try a sharper photo in good light."
NOTHING_FOUND = (
    "No results or medicines were found in this document. A report in words (an X-ray, a scan, a discharge summary) "
    "has none to chart; for anything else, try a sharper photo in good light."
)
TOO_LONG = "This document took too long to read. Try again, or add it in two parts."
OVER_CAP = "Read without Care+ today (today's limit was reached): check the values against the report, or try again tomorrow."
# Pages that arrive after a document was read: it's read again once the set is complete, or once no page has come
# for `QUIET` (whatever has arrived by then), at most `MAX_REREADS` times, and never past the day's cap.
QUIET = timedelta(minutes=10)
MAX_REREADS = 2
LATE_UNREAD = "Pages that arrived later weren't read."
LATE_OVER_CAP = "Pages that arrived later weren't read: today's limit was reached."
# The worker stops a reading at its job timeout (three minutes). A reading cancelled after this long ran out of
# time; one cancelled sooner was cut by a restart, and is read again.
TIMED_OUT_AFTER = 170.0


async def _claim(document_id: uuid.UUID) -> bool:
    """Marks the document as being read, unless it isn't waiting to be read or another worker already is."""
    now = datetime.now(UTC)
    async with SessionLocal() as session:
        claimed = await session.scalar(
            update(Document)
            .where(
                Document.id == document_id,
                Document.status == DocumentStatus.processing,
                or_(Document.reading_since.is_(None), Document.reading_since < now - STALE),
            )
            .values(reading_since=now, attempts=Document.attempts + 1)
            .returning(Document.id)
            .execution_options(synchronize_session=False)
        )
        await session.commit()
    return claimed is not None


async def pages_of(session, document: Document) -> list[Document]:  # type: ignore[no-untyped-def]
    """The document's pages in order: every row sharing its group, or just itself."""
    if not document.group_id:
        return [document]
    rows = (
        await session.scalars(
            select(Document)
            .where(Document.user_id == document.user_id, Document.group_id == document.group_id)
            .order_by(Document.page_index, Document.created_at)
        )
    ).all()
    return list(rows) or [document]


async def _same_file(session, document: Document, pages: list[Document]) -> Document | None:  # type: ignore[no-untyped-def]
    """An earlier document of this person's, already read, made of exactly the same files."""
    hashes = [page.content_hash for page in pages]
    if not all(hashes):
        return None
    candidates = (
        await session.scalars(
            select(Document).where(
                Document.user_id == document.user_id,
                Document.id != document.id,
                Document.content_hash == hashes[0],
                Document.status == DocumentStatus.ready,
                Document.kind == document.kind,
            )
        )
    ).all()
    for candidate in candidates:
        if candidate.extracted and [page.content_hash for page in await pages_of(session, candidate)] == hashes:
            return candidate
    return None


async def _read(session, document: Document, pages: list[Document]) -> tuple[Extracted, int, int]:  # type: ignore[no-untyped-def]
    """Reads every page's text, then the document: a lab report in parts (all of it, however long), a prescription
    from its pictures. Returns what was read, the pages read and the tokens used."""
    texts: list[str] = []
    files: list[tuple[bytes, str]] = []
    notes: list[str] = []
    total = 0
    for number, page in enumerate(pages, start=1):
        left = MAX_PAGES - total
        if left <= 0:
            break
        try:
            data = await storage.load(page.storage_key)
            layer = (page.text_layer or {}).get("text") if isinstance(page.text_layer, dict) else None
            reading = await asyncio.to_thread(read_text, data, page.content_type, left, layer)
        except Exception:
            # One page that won't open (a damaged file) doesn't lose the rest of the document.
            log.warning("document %s: page %d couldn't be opened", document.id, number, exc_info=True)
            notes.append(f"Page {number} couldn't be opened and was left out.")
            total += 1
            continue
        texts += reading.texts
        files.append((data, page.content_type))
        notes += reading.notes
        total += min(reading.pages, left)
    if not files:
        raise ValueError("no page of the document could be opened")
    if total >= MAX_PAGES and len(pages) > MAX_PAGES:
        notes.append(f"Only the first {MAX_PAGES} pages were read.")
    if (document.page_count or 0) > len(pages):
        notes.append(f"Read {len(pages)} of {document.page_count} pages: the others hadn't arrived.")
    # Past today's cap: read by rules only. Otherwise the check holds a share of the cap while the model reads,
    # which `usage.add` always gives back (with what was really used), even when reading fails.
    over = await usage.over_cap(session, document.user_id)
    if over:
        notes.append(OVER_CAP)
    with metering() as meter:
        try:
            if document.kind == "lab_report":
                extracted = await read_lab(texts, use_model=not over)
            else:
                extracted = await read_prescription(files, "\n\n".join(texts), use_model=not over)
        finally:
            if not over:
                await usage.add(session, document.user_id, meter, "document")
    extracted.notes = list(dict.fromkeys(notes + extracted.notes))
    return extracted, total, meter.total


async def process_document(document_id: uuid.UUID) -> str:
    if not await _claim(document_id):
        async with SessionLocal() as session:
            document = await session.get(Document, document_id)
        return document.status if document is not None else "missing"
    started = time.monotonic()
    async with SessionLocal() as session:
        document = await session.get(Document, document_id)
        if document is None:
            return "missing"
        values: dict = {"reading_since": None}
        pages: list[Document] = []
        try:
            pages = await pages_of(session, document)
            earlier = await _same_file(session, document, pages)
            if earlier is not None:
                # The same file again: what was read last time, without reading it again.
                extracted = Extracted.model_validate(earlier.extracted)
                extracted.duplicate_of = earlier.group_id or earlier.client_id
                read = earlier.pages
            else:
                extracted, read, _ = await _read(session, document, pages)
            values |= {"extracted": extracted.model_dump(mode="json"), "document_date": extracted.date, "pages": read}
            if not extracted.results and not extracted.findings and not extracted.items:
                values |= {"status": DocumentStatus.failed, "error": NOTHING_FOUND}
            else:
                values |= {"status": DocumentStatus.ready, "error": None}
        except asyncio.CancelledError:
            # Stopped by the worker. Out of time: say so now, rather than leave it "processing" for the sweep to
            # try twice more and then blame the photo. Stopped by a restart: left as it is, and read again.
            if time.monotonic() - started >= TIMED_OUT_AFTER:
                log.warning("document %s ran out of time", document_id)
                await session.rollback()
                await session.execute(
                    update(Document)
                    .where(Document.id == document_id, Document.status == DocumentStatus.processing)
                    .values(reading_since=None, status=DocumentStatus.failed, error=TOO_LONG)
                    .execution_options(synchronize_session=False)
                )
                await session.commit()
            else:
                # Let go of the claim, so the retry after the restart reads it at once instead of the sweep later.
                await session.rollback()
                await session.execute(
                    update(Document)
                    .where(Document.id == document_id, Document.status == DocumentStatus.processing)
                    .values(reading_since=None)
                    .execution_options(synchronize_session=False)
                )
                await session.commit()
            raise
        except Exception:
            # Never log the document's contents: only that it failed.
            log.exception("document %s failed", document_id)
            values |= {"status": DocumentStatus.failed, "error": UNREADABLE}
        # Only while it's still there and still this reading's: deleted meanwhile, it stays deleted.
        saved = await session.scalar(
            update(Document)
            .where(Document.id == document_id, Document.status == DocumentStatus.processing)
            .values(**values)
            .returning(Document.id)
            .execution_options(synchronize_session=False)
        )
        await session.commit()
        if saved is None:
            return "missing"
        # A page that arrived while this was being read (a slow upload) wasn't in it. With the set now complete it's
        # read again at once; otherwise the sweep reads it once the pages stop coming (`reread_quiet`).
        if document.group_id and pages and document.page_count:
            arrived = await session.scalar(
                select(func.count())
                .select_from(Document)
                .where(Document.user_id == document.user_id, Document.group_id == document.group_id)
            )
            if len(pages) < (arrived or 0) >= document.page_count and await reread(session, document_id):
                return "processing"
        metrics.documents.labels(kind=document.kind, result=values["status"]).inc()
        await _tell(document, ready=values["status"] == DocumentStatus.ready)
        return values["status"]


async def reread(session, document_id: uuid.UUID) -> bool:  # type: ignore[no-untyped-def]
    """Reads a document again with pages that arrived after it was read, straight away. Not more than
    `MAX_REREADS` times, and not past today's cap: then the earlier reading stays, with a note that the later pages
    weren't read (and nothing is read for nothing). True when it was queued."""
    document = await session.scalar(select(Document).where(Document.id == document_id).execution_options(populate_existing=True))
    if document is None or document.status not in (DocumentStatus.ready, DocumentStatus.failed):
        return False
    if document.rereads >= MAX_REREADS:
        await _note(session, document, LATE_UNREAD)
        return False
    if await _past_cap(session, document.user_id):
        await _note(session, document, LATE_OVER_CAP)
        return False
    again = await session.scalar(
        update(Document)
        .where(
            Document.id == document_id,
            Document.status.in_([DocumentStatus.ready, DocumentStatus.failed]),
            Document.rereads < MAX_REREADS,
        )
        .values(status=DocumentStatus.processing, reading_since=None, attempts=0, error=None, rereads=Document.rereads + 1)
        .returning(Document.id)
        .execution_options(synchronize_session=False)
    )
    await session.commit()
    if again is None:
        return False
    try:
        await jobs.enqueue_document(document_id)
    except Exception:
        log.warning("couldn't queue document %s again; the sweep will", document_id, exc_info=True)
    return True


async def _past_cap(session, user_id: uuid.UUID) -> bool:  # type: ignore[no-untyped-def]
    """Whether today's tokens are used up. Only the check: `usage.over_cap` would also hold a share of the cap."""
    cap = get_settings().care_daily_tokens
    return cap <= 0 or await usage.tokens_today(session, user_id) >= cap


async def _note(session, document: Document, note: str) -> None:  # type: ignore[no-untyped-def]
    """Adds a note to a document's reading, once."""
    if not isinstance(document.extracted, dict):
        return
    notes = list(document.extracted.get("notes") or [])
    if note in notes:
        return
    document.extracted = {**document.extracted, "notes": [*notes, note]}
    await session.commit()


async def reread_quiet(now: datetime | None = None) -> int:
    """For the sweep: documents read without all their pages, where more have arrived since and none for `QUIET`,
    are read again with what's there (`reread`). Returns how many were queued."""
    now = now or datetime.now(UTC)
    queued = 0
    async with SessionLocal() as session:
        leads = (
            await session.scalars(
                select(Document).where(
                    Document.status.in_([DocumentStatus.ready, DocumentStatus.failed]),
                    Document.group_id.is_not(None),
                    Document.page_count.is_not(None),
                    func.coalesce(Document.pages, 0) < Document.page_count,
                    Document.rereads < MAX_REREADS,
                    Document.updated_at < now - QUIET,
                    Document.updated_at > now - timedelta(days=1),
                    or_(Document.page_index.is_(None), Document.page_index == 0),
                )
            )
        ).all()
        for lead in leads:
            arrived, latest = (
                await session.execute(
                    select(func.count(), func.max(Document.created_at)).where(
                        Document.user_id == lead.user_id, Document.group_id == lead.group_id
                    )
                )
            ).one()
            if arrived > (lead.pages or 0) and latest is not None and latest < now - QUIET:
                queued += await reread(session, lead.id)
    if queued:
        log.info("document sweep: %d read again with pages that came later", queued)
    return queued


async def _tell(document: Document, ready: bool) -> None:
    """A push when a document has been read, for when the app stopped waiting (it polls for a minute). Once per
    document: only its first page is read (and a page sent alone as "<file>-<page>" only counts as page 0). Nothing
    from the document goes in it."""
    client_id = document.client_id or ""
    if not document.group_id and re.search(r"-\d+$", client_id) and not client_id.endswith("-0"):
        return
    name = document.group_id or client_id.removesuffix("-0") or str(document.id)
    try:
        await jobs.enqueue_push(
            [document.user_id],
            Push(
                title="Your document is ready" if ready else "Couldn't read your document",
                body="Tap to see what was read." if ready else "Tap to try again with a sharper photo.",
                kind="documents",
                route={"screen": "documents", "kind": document.kind},
                collapse_id=f"document-{name}",
            ),
        )
    except Exception:
        log.warning("couldn't queue the push for document %s", document.id, exc_info=True)


async def sweep_stuck(now: datetime | None = None) -> dict:
    """Documents left "processing" for over 10 minutes (the worker was down or restarted mid-reading, or the job
    was never queued): queued again, or failed once they've been tried a few times."""
    now = now or datetime.now(UTC)
    requeued: list[uuid.UUID] = []
    failed = 0
    async with SessionLocal() as session:
        stuck = (
            await session.scalars(
                select(Document).where(
                    Document.status == DocumentStatus.processing,
                    Document.updated_at < now - STALE,
                    or_(Document.reading_since.is_(None), Document.reading_since < now - STALE),
                )
            )
        ).all()
        for document in stuck:
            if document.attempts >= MAX_ATTEMPTS:
                document.status = DocumentStatus.failed
                document.error = UNREADABLE
                document.reading_since = None
                failed += 1
            else:
                # Touched, so the next sweep waits another 10 minutes for it.
                document.reading_since = None
                document.updated_at = now
                requeued.append(document.id)
        await session.commit()
    for document_id in requeued:
        try:
            await jobs.enqueue_document(document_id)
        except Exception:
            log.warning("couldn't queue stuck document %s", document_id, exc_info=True)
    if requeued or failed:
        log.info("document sweep: %d queued again, %d given up", len(requeued), failed)
    return {"requeued": len(requeued), "failed": failed}
