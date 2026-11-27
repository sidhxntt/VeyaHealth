"""The background worker: `arq app.worker.WorkerSettings`."""

import logging
import uuid

from arq.connections import RedisSettings

from app.config import get_settings
from app.services.documents.pipeline import process_document

logging.basicConfig(level=get_settings().log_level)


async def process_document_job(ctx: dict, document_id: str) -> str:
    return await process_document(uuid.UUID(document_id))


class WorkerSettings:
    functions = [process_document_job]
    redis_settings = RedisSettings.from_dsn(get_settings().redis_url)
    max_jobs = 4
    job_timeout = 180
    max_tries = 2
