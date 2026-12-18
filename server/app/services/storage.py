"""File storage for uploaded documents, encrypted before they're written.

With S3_BUCKET set, files go to S3 (locally RustFS in Docker, `make up`; live, real S3 in ap-south-1 with
S3_ENDPOINT unset). Without it (the tests), to the local disk under STORAGE_DIR. Keys are `<user>/<document>.bin`.
"""

import asyncio
import logging
import uuid
from functools import lru_cache
from pathlib import Path
from typing import Any

import boto3
from botocore.config import Config

from app.config import get_settings
from app.security.crypto import decrypt_bytes, encrypt_bytes

log = logging.getLogger(__name__)


def new_key(user_id: uuid.UUID, document_id: uuid.UUID) -> str:
    return f"{user_id}/{document_id}.bin"


@lru_cache
def _s3() -> Any:
    settings = get_settings()
    return boto3.client(
        "s3",
        endpoint_url=settings.s3_endpoint or None,
        region_name=settings.s3_region,
        aws_access_key_id=settings.s3_access_key or None,
        aws_secret_access_key=settings.s3_secret_key or None,
        config=Config(retries={"max_attempts": 3, "mode": "standard"}, s3={"addressing_style": "path"}),
    )


def _path(key: str) -> Path:
    root = Path(get_settings().storage_dir).resolve()
    path = (root / key).resolve()
    if root not in path.parents:
        raise ValueError("Bad storage key")
    return path


async def save(key: str, data: bytes) -> None:
    sealed = encrypt_bytes(data)
    settings = get_settings()
    if settings.uses_s3:
        await asyncio.to_thread(_s3().put_object, Bucket=settings.s3_bucket, Key=key, Body=sealed, ContentType="application/octet-stream")
        return
    path = _path(key)

    def write() -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(sealed)

    await asyncio.to_thread(write)


async def stored(key: str) -> bytes:
    """The bytes as kept (encrypted), for the tests to check nothing is stored in the clear."""
    settings = get_settings()
    if settings.uses_s3:

        def read() -> bytes:
            return _s3().get_object(Bucket=settings.s3_bucket, Key=key)["Body"].read()

        return await asyncio.to_thread(read)
    return await asyncio.to_thread(_path(key).read_bytes)


async def load(key: str) -> bytes:
    return decrypt_bytes(await stored(key))


async def delete(key: str) -> None:
    """Removes a file. Never raises: the row it belonged to is already gone by the time this runs (deleting a
    document, or an account), so storage that can't be reached must not turn that into an error. A file left behind
    is logged (the key holds ids only)."""
    settings = get_settings()
    try:
        if settings.uses_s3:
            await asyncio.to_thread(_s3().delete_object, Bucket=settings.s3_bucket, Key=key)
        else:
            await asyncio.to_thread(_path(key).unlink, True)
    except Exception as error:
        # On S3 deleting a missing key succeeds, so a ClientError here is a real failure (access denied, say).
        log.error("couldn't delete stored file %s (%s): it's left behind", key, type(error).__name__)


async def ready() -> bool:
    """For /health: the bucket can be reached (always true on the local disk)."""
    settings = get_settings()
    if not settings.uses_s3:
        return True
    try:
        await asyncio.to_thread(_s3().head_bucket, Bucket=settings.s3_bucket)
    except Exception:
        return False
    return True
