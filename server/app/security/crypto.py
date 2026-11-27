"""Encryption at rest. Health data (record payloads, extracted document
results, uploaded files) is encrypted with Fernet (AES-128-CBC + HMAC-SHA256)
before it reaches the database or disk. `ENCRYPTION_KEYS` holds one or more
keys, newest first; data written with an older key still decrypts."""

import json
from functools import lru_cache
from typing import Any

from cryptography.fernet import Fernet, MultiFernet
from sqlalchemy import LargeBinary
from sqlalchemy.types import TypeDecorator

from app.config import get_settings

# A fixed key for development and tests only. Production refuses to start without real keys.
_DEV_KEY = "AYq5MjE7jDa3agXrEdmlpYJmTnK_6lpoyJdJ7a-Z0N8="


@lru_cache
def cipher() -> MultiFernet:
    settings = get_settings()
    keys = settings.encryption_keys
    if not keys:
        if not settings.is_dev:
            raise RuntimeError("ENCRYPTION_KEYS must be set outside development")
        keys = [_DEV_KEY]
    return MultiFernet([Fernet(key.encode()) for key in keys])


def encrypt_bytes(data: bytes) -> bytes:
    return cipher().encrypt(data)


def decrypt_bytes(token: bytes) -> bytes:
    return cipher().decrypt(token)


def new_key() -> str:
    return Fernet.generate_key().decode()


class EncryptedJSON(TypeDecorator[Any]):
    """A JSON value stored as an encrypted blob."""

    impl = LargeBinary
    cache_ok = True

    def process_bind_param(self, value: Any, dialect: Any) -> bytes | None:
        if value is None:
            return None
        return encrypt_bytes(json.dumps(value, separators=(",", ":"), ensure_ascii=False).encode())

    def process_result_value(self, value: bytes | None, dialect: Any) -> Any:
        if value is None:
            return None
        return json.loads(decrypt_bytes(value))
