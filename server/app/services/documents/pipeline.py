"""Reading one uploaded document: claim it, decrypt its pages, read their text together, extract once, save.

A document of several pages is read as one (every page's text, one extraction) and the result goes on its first
page's row. Reading is claimed first (`reading_since`), so a second job for the same document (the wait for its
pages ending just as the last page arrives, or the stuck-document sweep) does nothing. A document deleted while
it's being read is left deleted. Reading by the model counts against the person's daily cap; past it, documents
are still read, by rules only.
"""

import asyncio
import logging
import re
import uuid
from datetime import UTC, datetime, timedelta

from sqlalchemy import or_, select, update

from app.db import SessionLocal
from app.models import Document, DocumentStatus
from app.observability import metrics
from app.schemas.documents import Extracted
from app.services import jobs, storage, usage
from app.services.documents.extract import extract
from app.services.documents.ocr import MAX_PAGES, read_text
from app.services.llm import metering
from app.services.push import Push

log = logging.getLogger(__name__)

# A reading started longer ago than this has died with its worker (jobs time out after 3 minutes).
STALE = timedelta(minutes=10)
# Readings started this many times without finishing are given up on by the sweep.
MAX_ATTEMPTS = 3

UNREADABLE = "Couldn't read this document. Try a sharper photo in good light."
NOTHING_FOUND = "Couldn't find any results or medicines. Try a sharper photo in good light."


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
    """Reads every page's text, then extracts once. Returns what was read, the pages read and the tokens used."""
    texts: list[str] = []
    notes: list[str] = []
    total = 0
    for page in pages:
        left = MAX_PAGES - total
        if left <= 0:
            break
        data = await storage.load(page.storage_key)
        reading = await asyncio.to_thread(read_text, data, page.content_type, left)
        texts.append(reading.text)
        notes += reading.notes
        total += min(reading.pages, left)
    if len(texts) < len(pages):
        notes.append(f"Only the first {MAX_PAGES} pages were read.")
    if (document.page_count or 0) > len(pages):
        notes.append(f"Read {len(pages)} of {document.page_count} pages: the others hadn't arrived.")
    # Past today's cap: read by rules only. Otherwise the check holds a share of the cap while the model reads,
    # which `usage.add` always gives back (with what was really used), even when reading fails.
    over = await usage.over_cap(session, document.user_id)
    with metering() as meter:
        try:
            extracted = await extract("\n\n".join(texts), document.kind, use_model=not over)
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
    async with SessionLocal() as session:
        document = await session.get(Document, document_id)
        if document is None:
            return "missing"
        values: dict = {"reading_since": None}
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
            if not extracted.results and not extracted.items:
                values |= {"status": DocumentStatus.failed, "error": NOTHING_FOUND}
            else:
                values |= {"status": DocumentStatus.ready, "error": None}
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
        metrics.documents.labels(kind=document.kind, result=values["status"]).inc()
        await _tell(document, ready=values["status"] == DocumentStatus.ready)
        return values["status"]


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
