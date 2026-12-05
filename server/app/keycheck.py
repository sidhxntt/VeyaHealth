"""Checks that ENCRYPTION_KEYS can still read what's stored, without printing any key.

    python -m app.keycheck            # `make keys-check`: oldest and newest values of every encrypted column, and
                                      # the oldest and newest document files; which key reads each; exit 1 if any
                                      # can't be read
    python -m app.keycheck --rotate   # re-encrypts every value and file with the first key, so an older key can
                                      # be retired (see README › Production › Encryption keys)

The API runs a small check at startup (`startup_check`) and logs the result; in production it refuses to start when
nothing it sampled can be read (the wrong keys would otherwise write new data no other deploy can read).

Encrypted columns are found from the models (every EncryptedJSON column), plus Idempotency-Key replies. Keys are
named by position only ("key 1" is the first in ENCRYPTION_KEYS).
"""

import argparse
import asyncio
import logging
import sys
from collections import Counter
from dataclasses import dataclass, field

from cryptography.fernet import Fernet, InvalidToken
from sqlalchemy import Table, text
from sqlalchemy.ext.asyncio import AsyncSession

import app.models  # noqa: F401  (every table is on the metadata)
from app.config import get_settings
from app.db import Base, SessionLocal, engine
from app.security.crypto import EncryptedJSON, cipher
from app.services import storage

log = logging.getLogger(__name__)


@dataclass
class Report:
    # How many sampled values each key read, by position (1 = first).
    by_key: Counter[int] = field(default_factory=Counter)
    # Where unreadable values were found ("records.payload", "files"), with counts.
    unreadable: Counter[str] = field(default_factory=Counter)

    @property
    def checked(self) -> int:
        return sum(self.by_key.values()) + sum(self.unreadable.values())

    @property
    def ok(self) -> bool:
        return not self.unreadable

    def summary(self) -> str:
        if not self.checked:
            return "encryption keys: nothing stored yet to check"
        keys = ", ".join(f"key {position}: {count}" for position, count in sorted(self.by_key.items())) or "none"
        line = f"encryption keys: {self.checked} stored value(s) checked; read by {keys}"
        if self.unreadable:
            line += "; UNREADABLE: " + ", ".join(f"{where} {count}" for where, count in sorted(self.unreadable.items()))
        return line


def _fernets() -> list[Fernet]:
    return list(cipher()._fernets)


def which_key(token: bytes) -> int | None:
    """The position (1 = first) of the key that reads `token`, or None if none does."""
    for position, fernet in enumerate(_fernets(), start=1):
        try:
            fernet.decrypt(token)
        except InvalidToken:
            continue
        return position
    return None


def encrypted_columns() -> list[tuple[Table, str]]:
    found: list[tuple[Table, str]] = []
    for table in Base.metadata.sorted_tables:
        for column in table.columns:
            if isinstance(column.type, EncryptedJSON):
                found.append((table, column.name))
    return found


async def _sample(session: AsyncSession, table: str, column: str, order: str, per_end: int) -> list[bytes]:
    values: list[bytes] = []
    for direction in ("ASC", "DESC"):
        rows = await session.execute(
            text(f"SELECT {column} FROM {table} WHERE {column} IS NOT NULL ORDER BY {order} {direction} LIMIT :n"),  # noqa: S608
            {"n": per_end},
        )
        values += [bytes(row[0]) for row in rows]
    return values


async def check(per_end: int = 5, files: bool = True) -> Report:
    """Tries the oldest and newest `per_end` values of each encrypted column (and of document files)."""
    report = Report()
    async with SessionLocal() as session:
        sources = [
            (table.name, column, "created_at" if "created_at" in table.c else table.primary_key.columns.values()[0].name)
            for table, column in encrypted_columns()
        ]
        sources.append(("idempotency_keys", "body", "created_at"))
        for table, column, order in sources:
            for token in await _sample(session, table, column, order, per_end):
                position = which_key(token)
                if position is None:
                    report.unreadable[f"{table}.{column}"] += 1
                else:
                    report.by_key[position] += 1
        if files:
            keys = [
                row[0]
                for direction in ("ASC", "DESC")
                for row in await session.execute(
                    text(f"SELECT storage_key FROM documents ORDER BY created_at {direction} LIMIT :n"),  # noqa: S608
                    {"n": max(1, per_end // 2)},
                )
            ]
            for key in dict.fromkeys(keys):
                try:
                    sealed = await storage.stored(key)
                except Exception:
                    log.warning("keys check: a document file couldn't be fetched", exc_info=True)
                    continue
                position = which_key(sealed)
                if position is None:
                    report.unreadable["files"] += 1
                else:
                    report.by_key[position] += 1
    return report


async def rotate(batch: int = 500) -> dict[str, int]:
    """Re-encrypts with the first key every value and file another key wrote. Safe while the app runs: a value is
    only replaced if it hasn't changed since it was read. Idempotency-Key replies are left: they're gone in a day."""
    first = _fernets()[0]
    changed: Counter[str] = Counter()
    async with SessionLocal() as session:
        for table, column in encrypted_columns():
            if [c.name for c in table.primary_key.columns] != ["id"]:
                continue
            after = None
            while True:
                rows = (
                    await session.execute(
                        text(
                            f"SELECT id, {column} FROM {table.name} WHERE {column} IS NOT NULL"  # noqa: S608
                            + (" AND id > :after" if after else "")
                            + " ORDER BY id LIMIT :n"
                        ),
                        {"after": after, "n": batch} if after else {"n": batch},
                    )
                ).all()
                if not rows:
                    break
                for row_id, value in rows:
                    token = bytes(value)
                    position = which_key(token)
                    if position in (1, None):
                        continue
                    fresh = first.encrypt(cipher().decrypt(token))
                    result = await session.execute(
                        text(f"UPDATE {table.name} SET {column} = :fresh WHERE id = :id AND {column} = :old"),  # noqa: S608
                        {"fresh": fresh, "id": row_id, "old": token},
                    )
                    changed[f"{table.name}.{column}"] += result.rowcount or 0
                await session.commit()
                after = rows[-1][0]
        keys = (await session.execute(text("SELECT storage_key FROM documents"))).scalars().all()
    for key in keys:
        try:
            sealed = await storage.stored(key)
        except Exception:
            log.warning("keys rotate: a document file couldn't be fetched", exc_info=True)
            continue
        if which_key(sealed) not in (1, None):
            await storage.save(key, cipher().decrypt(sealed))
            changed["files"] += 1
    return dict(changed)


async def startup_check() -> None:
    """A few values only, no files: logged at startup. Raises in production when none of them can be read."""
    try:
        report = await check(per_end=2, files=False)
    except Exception as error:
        log.warning("encryption keys not checked at startup: %s", type(error).__name__)
        return
    if report.ok:
        log.info(report.summary())
        return
    log.error(report.summary())
    if get_settings().env == "production" and not report.by_key:
        raise RuntimeError("ENCRYPTION_KEYS can't read any stored data: is this the right key set? (make keys-check)")


def main() -> None:
    logging.basicConfig(level=logging.WARNING)
    parser = argparse.ArgumentParser(description="Check (or rotate to the first of) ENCRYPTION_KEYS. Never prints a key.")
    parser.add_argument("--rotate", action="store_true", help="re-encrypt everything with the first key")
    args = parser.parse_args()
    print(f"{len(_fernets())} key(s) configured")

    async def run() -> Report:
        try:
            if args.rotate:
                changed = await rotate()
                done = ", ".join(f"{where} {count}" for where, count in sorted(changed.items())) or "nothing needed it"
                print(f"re-encrypted with key 1: {done}")
            return await check()
        finally:
            await engine.dispose()

    report = asyncio.run(run())
    print(report.summary())
    sys.exit(0 if report.ok else 1)


if __name__ == "__main__":
    main()
