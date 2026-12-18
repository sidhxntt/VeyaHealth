"""Lab reports and prescriptions: upload a photo or PDF (or a document's pages, one at a time), then poll until
it's read.

A document of several pages: send each page with `group` (the app's id for the document), `page` (0, 1, …) and
`page_count`. A page the app rendered from a PDF comes with that page's own `text`, read instead of OCR. Pages are kept as they arrive and read together once they're all in, or once a short wait has passed
(DOCUMENT_PAGE_WAIT_SECONDS); what was read is on page 0's row, and the other pages are `stored`. With `read`
false the pages are only kept (the phone read the document itself); `POST /{id}/retry` reads them later.

Older apps send each page on its own as "<fileID>-<page>": page 0 is read (with any of its pages already in), the
later ones are kept without being read on their own.

An upload with a `client_id` this person already sent returns that document again (200), so a retry after a lost
reply never stores or reads a copy. Pages count against DOCUMENT_PAGES_PER_HOUR.
"""

import hashlib
import logging
import re
import uuid
from datetime import datetime
from typing import Annotated

from fastapi import APIRouter, File, Form, HTTPException, Query, Response, UploadFile, status
from redis.exceptions import RedisError
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import defer

from app.api.deps import CurrentUser, SessionDep
from app.config import get_settings
from app.models import Document, DocumentStatus
from app.schemas.documents import DocumentOut, Extracted
from app.services import jobs, ratelimit, storage
from app.services.documents.ocr import sniff
from app.services.documents.pipeline import reread

log = logging.getLogger(__name__)

router = APIRouter(prefix="/v1/documents", tags=["documents"])

KINDS = {"lab_report", "prescription"}
# How older apps named each page: "<fileID>-<page>".
OLD_PAGE = re.compile(r"^(?P<group>[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12})-(?P<page>\d{1,3})$")


def _out(document: Document, brief: bool = False) -> DocumentOut:
    """`brief` leaves the reading out (and never touches it: in a brief list it wasn't loaded)."""
    return DocumentOut(
        id=document.id,
        client_id=document.client_id,
        group_id=document.group_id,
        page_index=document.page_index,
        page_count=document.page_count,
        kind=document.kind,
        status=document.status,
        content_type=document.content_type,
        size_bytes=document.size_bytes,
        pages=document.pages,
        error=document.error,
        extracted=Extracted.model_validate(document.extracted) if not brief and document.extracted else None,
        created_at=document.created_at,
        updated_at=document.updated_at,
    )


async def _owned(session: SessionDep, user: CurrentUser, document_id: uuid.UUID) -> Document:
    document = await session.get(Document, document_id)
    if document is None or document.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document not found")
    return document


async def _sent(session: SessionDep, user_id: uuid.UUID, client_id: str) -> Document | None:
    return await session.scalar(select(Document).where(Document.user_id == user_id, Document.client_id == client_id))


async def _first_page(session: SessionDep, user_id: uuid.UUID, group: str) -> Document | None:
    return await session.scalar(
        select(Document).where(Document.user_id == user_id, Document.group_id == group, Document.page_index == 0).limit(1)
    )


async def read_later(document_id: uuid.UUID) -> None:
    """Reads the document once the wait for its other pages is over (whatever has arrived by then)."""
    await jobs.enqueue_document(document_id, defer_by=get_settings().document_page_wait_seconds)


async def _queue(document_id: uuid.UUID, later: bool = False) -> None:
    """Queues the reading. If Redis is down the upload still succeeds (202, not the usual 503): the row is saved,
    and the stuck-document sweep queues it once Redis is back."""
    try:
        await (read_later(document_id) if later else jobs.enqueue_document(document_id))
    except (jobs.QueueUnavailable, RedisError, OSError):
        log.warning("couldn't queue document %s; the sweep will", document_id)


@router.post("", response_model=DocumentOut, status_code=status.HTTP_202_ACCEPTED)
async def upload(
    session: SessionDep,
    user: CurrentUser,
    response: Response,
    file: Annotated[UploadFile, File(description="A photo or PDF")],
    kind: Annotated[str, Form(description="lab_report or prescription")],
    client_id: Annotated[str | None, Form(max_length=64)] = None,
    group: Annotated[str | None, Form(max_length=64, description="The app's id for the document this page is part of")] = None,
    page: Annotated[int | None, Form(ge=0, le=99, description="This page's place in the document, from 0")] = None,
    page_count: Annotated[int | None, Form(ge=1, le=100, description="How many pages the document has")] = None,
    read: Annotated[bool, Form(description="false: keep it without reading it (the phone already did)")] = True,
    text: Annotated[str | None, Form(max_length=60_000, description="The page's own text, when it's a PDF page the app rendered")] = None,
) -> DocumentOut:
    """Stores the file encrypted and, unless `read` is false, starts reading it (with the document's other pages).
    Poll page 0's row until `status` is `ready` (or `failed`)."""
    if kind not in KINDS:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "kind must be lab_report or prescription")
    if group is None and client_id and (old := OLD_PAGE.match(client_id)):
        group, page = old["group"], int(old["page"])
    if group is not None:
        page = page or 0
        if page_count is not None and page >= page_count:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "page must be less than page_count")
    if client_id and (sent := await _sent(session, user.id, client_id)) is not None:
        response.status_code = status.HTTP_200_OK
        return _out(sent)

    settings = get_settings()
    if not await ratelimit.allow_window(f"document-pages:{user.id}", settings.document_pages_per_hour, 3600):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "That's a lot of pages for one hour. Try again later.")
    limit = settings.max_upload_mb * 1024 * 1024
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, f"Files can be up to {settings.max_upload_mb} MB")
    if not data:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "The file is empty")
    # What the file is, from its bytes: the type the app declares isn't trusted.
    content_type = sniff(data)
    if content_type is None:
        raise HTTPException(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "Upload a JPEG, PNG, HEIC or PDF")

    first = group is None or page == 0
    document_id = uuid.uuid4()
    key = storage.new_key(user.id, document_id)
    await storage.save(key, data)
    document = Document(
        id=document_id,
        user_id=user.id,
        client_id=client_id,
        group_id=group,
        page_index=page if group is not None else None,
        page_count=page_count,
        kind=kind,
        status=DocumentStatus.processing if read and first else DocumentStatus.stored,
        content_type=content_type,
        size_bytes=len(data),
        content_hash=hashlib.sha256(data).hexdigest(),
        storage_key=key,
        text_layer={"text": text} if text and text.strip() else None,
    )
    session.add(document)
    try:
        await session.commit()
    except IntegrityError:
        # The same page arriving twice at once: keep the first, and never leave the second's file behind.
        await session.rollback()
        await storage.delete(key)
        if client_id and (sent := await _sent(session, user.id, client_id)) is not None:
            response.status_code = status.HTTP_200_OK
            return _out(sent)
        raise
    except BaseException:
        await storage.delete(key)
        raise

    lead = document if first else (await _first_page(session, user.id, group) if group else None)
    if lead is not None and lead.status == DocumentStatus.processing:
        if group is None or lead.page_count is None:
            # A file on its own, or an older app's first page.
            if first:
                await _queue(lead.id)
        else:
            arrived = await session.scalar(
                select(func.count()).select_from(Document).where(Document.user_id == user.id, Document.group_id == group)
            )
            if (arrived or 0) >= lead.page_count:
                await _queue(lead.id)
            elif first:
                await _queue(lead.id, later=True)
        await session.refresh(document)
    elif (
        lead is not None
        and not first
        and lead.status in (DocumentStatus.ready, DocumentStatus.failed)
        and lead.page_count
        and (lead.pages or 0) < lead.page_count
    ):
        # A page arriving after its document was read (a slow upload, the app in the background): the reading
        # doesn't have it. Read again once the set is complete; until then the sweep waits for the pages to stop
        # coming (`pipeline.reread_quiet`), so a slow upload is read again once, not once a page.
        arrived = await session.scalar(
            select(func.count()).select_from(Document).where(Document.user_id == user.id, Document.group_id == group)
        )
        if (arrived or 0) >= lead.page_count:
            await reread(session, lead.id)
        await session.refresh(document)
    return _out(document)


@router.get("", response_model=list[DocumentOut])
async def list_documents(
    session: SessionDep,
    user: CurrentUser,
    brief: bool = False,
    limit: Annotated[int | None, Query(ge=1, le=500)] = None,
    before: datetime | None = None,
) -> list[DocumentOut]:
    """Every page row, newest first. `brief=true` leaves the readings out and never decrypts them: what the app asks
    for when it only needs each page's id. `limit` with `before` (the last row's `created_at`) pages through an
    account with years of documents; with neither, everything comes back, as before. A page's text layer is never
    read for a list."""
    query = select(Document).where(Document.user_id == user.id).options(defer(Document.text_layer))
    if brief:
        query = query.options(defer(Document.extracted))
    if before is not None:
        query = query.where(Document.created_at < before)
    query = query.order_by(Document.created_at.desc(), Document.id.desc())
    if limit is not None:
        query = query.limit(limit)
    rows = (await session.scalars(query)).all()
    return [_out(row, brief=brief) for row in rows]


@router.get("/{document_id}", response_model=DocumentOut)
async def get_document(document_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> DocumentOut:
    return _out(await _owned(session, user, document_id))


@router.get("/{document_id}/file")
async def get_file(document_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> Response:
    document = await _owned(session, user, document_id)
    return Response(
        await storage.load(document.storage_key), media_type=document.content_type, headers={"Cache-Control": "private, no-store"}
    )


@router.post("/{document_id}/retry", response_model=DocumentOut, status_code=status.HTTP_202_ACCEPTED)
async def retry(document_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> DocumentOut:
    """Reads the document again (all its pages), or for the first time when it was only kept. 409 while it's
    still being read, so a second tap can't start a second reading."""
    document = await _owned(session, user, document_id)
    if document.group_id and document.page_index:
        document = await _first_page(session, user.id, document.group_id) or document
    if document.status == DocumentStatus.processing:
        raise HTTPException(status.HTTP_409_CONFLICT, "This document is still being read.")
    if not await ratelimit.allow_window(f"document-pages:{user.id}", get_settings().document_pages_per_hour, 3600):
        raise HTTPException(status.HTTP_429_TOO_MANY_REQUESTS, "That's a lot of pages for one hour. Try again later.")
    document.status = DocumentStatus.processing
    document.error = None
    document.attempts = 0
    document.reading_since = None
    await session.commit()
    await _queue(document.id)
    await session.refresh(document)
    return _out(document)


@router.delete("/{document_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_document(document_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> None:
    document = await _owned(session, user, document_id)
    key = document.storage_key
    await session.delete(document)
    await session.commit()
    await storage.delete(key)
