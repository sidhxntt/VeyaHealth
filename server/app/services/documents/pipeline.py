"""Processing one uploaded document: decrypt, read its text, extract, save."""

import asyncio
import logging
import uuid

from app.db import SessionLocal
from app.models import Document, DocumentStatus
from app.services import storage
from app.services.documents.extract import extract
from app.services.documents.ocr import read_text

log = logging.getLogger(__name__)


async def process_document(document_id: uuid.UUID) -> str:
    async with SessionLocal() as session:
        document = await session.get(Document, document_id)
        if document is None:
            return "missing"
        try:
            data = await storage.load(document.storage_key)
            text, pages = await asyncio.to_thread(read_text, data, document.content_type)
            extracted = await extract(text, document.kind)
            document.extracted = extracted.model_dump(mode="json")
            document.document_date = extracted.date
            document.pages = pages
            if not extracted.results and not extracted.items:
                document.status = DocumentStatus.failed
                document.error = "Couldn't find any results or medicines. Try a sharper photo in good light."
            else:
                document.status = DocumentStatus.ready
                document.error = None
        except Exception:
            # Never log the document's contents: only that it failed.
            log.exception("document %s failed", document_id)
            document.status = DocumentStatus.failed
            document.error = "Couldn't read this document."
        await session.commit()
        return document.status
