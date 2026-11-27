"""Lab reports and prescriptions: upload a photo or PDF, then poll until it's read."""

import uuid
from typing import Annotated

from fastapi import APIRouter, File, Form, HTTPException, Response, UploadFile, status
from sqlalchemy import select

from app.api.deps import CurrentUser, SessionDep
from app.config import get_settings
from app.models import Document, DocumentStatus
from app.schemas.documents import DocumentOut, Extracted
from app.services import jobs, storage

router = APIRouter(prefix="/v1/documents", tags=["documents"])

ALLOWED = {"image/jpeg", "image/png", "image/heic", "image/heif", "application/pdf"}
KINDS = {"lab_report", "prescription"}


def _out(document: Document) -> DocumentOut:
    return DocumentOut(
        id=document.id,
        client_id=document.client_id,
        kind=document.kind,
        status=document.status,
        content_type=document.content_type,
        size_bytes=document.size_bytes,
        pages=document.pages,
        error=document.error,
        extracted=Extracted.model_validate(document.extracted) if document.extracted else None,
        created_at=document.created_at,
        updated_at=document.updated_at,
    )


async def _owned(session: SessionDep, user: CurrentUser, document_id: uuid.UUID) -> Document:
    document = await session.get(Document, document_id)
    if document is None or document.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document not found")
    return document


@router.post("", response_model=DocumentOut, status_code=status.HTTP_202_ACCEPTED)
async def upload(
    session: SessionDep,
    user: CurrentUser,
    file: Annotated[UploadFile, File(description="A photo or PDF")],
    kind: Annotated[str, Form(description="lab_report or prescription")],
    client_id: Annotated[str | None, Form(max_length=64)] = None,
) -> DocumentOut:
    """Stores the file encrypted and starts reading it. Poll the document until
    `status` is `ready` (or `failed`).

    TODO(page-reading): the app uploads every page as its own document
    (`client_id` "<fileID>-<page>"), so each page is read on its own. Store pages
    without reading them, or read a document's pages together."""
    if kind not in KINDS:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "kind must be lab_report or prescription")
    content_type = (file.content_type or "").lower()
    if content_type not in ALLOWED:
        raise HTTPException(status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "Upload a JPEG, PNG, HEIC or PDF")
    limit = get_settings().max_upload_mb * 1024 * 1024
    data = await file.read(limit + 1)
    if len(data) > limit:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, f"Files can be up to {get_settings().max_upload_mb} MB")
    if not data:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_CONTENT, "The file is empty")
    document_id = uuid.uuid4()
    key = storage.new_key(user.id, document_id)
    await storage.save(key, data)
    document = Document(
        id=document_id,
        user_id=user.id,
        client_id=client_id,
        kind=kind,
        status=DocumentStatus.processing,
        content_type=content_type,
        size_bytes=len(data),
        storage_key=key,
    )
    session.add(document)
    await session.commit()
    await jobs.enqueue_document(document.id)
    return _out(document)


@router.get("", response_model=list[DocumentOut])
async def list_documents(session: SessionDep, user: CurrentUser) -> list[DocumentOut]:
    rows = (await session.scalars(select(Document).where(Document.user_id == user.id).order_by(Document.created_at.desc()))).all()
    return [_out(row) for row in rows]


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
    document = await _owned(session, user, document_id)
    document.status = DocumentStatus.processing
    document.error = None
    await session.commit()
    await jobs.enqueue_document(document.id)
    return _out(document)


@router.delete("/{document_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_document(document_id: uuid.UUID, session: SessionDep, user: CurrentUser) -> None:
    document = await _owned(session, user, document_id)
    key = document.storage_key
    await session.delete(document)
    await session.commit()
    await storage.delete(key)
