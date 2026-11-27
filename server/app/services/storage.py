"""File storage for uploads, encrypted before they're written. Local disk here
(a Docker volume in dev); swap for object storage in production by keeping
these three functions."""

import asyncio
import uuid
from pathlib import Path

from app.config import get_settings
from app.security.crypto import decrypt_bytes, encrypt_bytes


def _path(key: str) -> Path:
    root = Path(get_settings().storage_dir).resolve()
    path = (root / key).resolve()
    if root not in path.parents:
        raise ValueError("Bad storage key")
    return path


def new_key(user_id: uuid.UUID, document_id: uuid.UUID) -> str:
    return f"{user_id}/{document_id}.bin"


async def save(key: str, data: bytes) -> None:
    path = _path(key)

    def write() -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(encrypt_bytes(data))

    await asyncio.to_thread(write)


async def load(key: str) -> bytes:
    return decrypt_bytes(await asyncio.to_thread(_path(key).read_bytes))


async def delete(key: str) -> None:
    await asyncio.to_thread(_path(key).unlink, True)
