"""Push notifications through Apple's APNs: HTTP/2 with a token signed by the team's APNs key.

The worker sends them (`send_push_job`); everything else queues one with `jobs.enqueue_push`. What a push says is
written to be safe on a lock screen: never a result, a medicine, a name or anything else from a person's records.
Each kind has a switch in the app (Profile › Notifications, `notify.<kind>` in the synced settings) that is
respected here too.
"""

import logging
import time
import uuid
from dataclasses import dataclass

import httpx
import jwt
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.models import Device, Record, RecordKind
from app.observability import metrics

log = logging.getLogger(__name__)
# httpx logs every request's URL at INFO, and an APNs URL holds the device token.
logging.getLogger("httpx").setLevel(logging.WARNING)

HOSTS = {"sandbox": "https://api.sandbox.push.apple.com", "production": "https://api.push.apple.com"}
# Apple's answers that mean the token will never work again (app deleted, token rotated, another app's token).
DEAD = {"BadDeviceToken", "Unregistered", "DeviceTokenNotForTopic"}


@dataclass(frozen=True)
class Push:
    title: str
    body: str
    # The switch in the app that turns this kind off (`notify.<kind>`), and the thread it groups under.
    kind: str
    # Where tapping it goes, read by the app: {"screen": "documents", "kind": "lab_report"}.
    route: dict | None = None
    # A newer push with the same id replaces the older one on the phone.
    collapse_id: str | None = None


def from_queue(message: object) -> Push | None:
    """A queued push's message back as a `Push`, or None when it isn't one (an older or broken job): the worker
    logs and skips it instead of failing."""
    if not isinstance(message, dict):
        return None
    known = {name: message[name] for name in ("title", "body", "kind", "route", "collapse_id") if name in message}
    if not all(isinstance(known.get(name), str) and known[name] for name in ("title", "body", "kind")):
        return None
    if not isinstance(known.get("route"), dict | None) or not isinstance(known.get("collapse_id"), str | None):
        return None
    return Push(**known)


@dataclass
class Result:
    sent: int = 0
    failed: int = 0
    removed: int = 0
    # Devices not tried: an APNs environment that isn't sandbox or production.
    skipped: int = 0


class _Token:
    """The provider token: one JWT, reused for 50 minutes (Apple wants a new one at least hourly, at most every 20 min)."""

    def __init__(self) -> None:
        self._value = ""
        self._made = 0.0

    def get(self) -> str:
        settings = get_settings()
        if time.time() - self._made > 50 * 60:
            key = settings.apns_key_text
            self._made = time.time()
            self._value = jwt.encode(
                {"iss": settings.apple_team_id, "iat": int(self._made)}, key, algorithm="ES256", headers={"kid": settings.apns_key_id}
            )
        return self._value


_token = _Token()
_clients: dict[str, httpx.AsyncClient] = {}


def configured() -> bool:
    settings = get_settings()
    return bool(settings.apns_key_id and settings.apple_team_id and settings.apns_key_text)


def _client(environment: str) -> httpx.AsyncClient:
    if environment not in _clients:
        _clients[environment] = httpx.AsyncClient(base_url=HOSTS[environment], http2=True, timeout=10)
    return _clients[environment]


async def close() -> None:
    for client in _clients.values():
        await client.aclose()
    _clients.clear()


async def _muted(session: AsyncSession, user_ids: list[uuid.UUID], kind: str) -> set[uuid.UUID]:
    """People who turned this kind off in the app (their settings record says `notify.<kind>: false`)."""
    rows = await session.scalars(
        select(Record).where(
            Record.user_id.in_(user_ids), Record.kind == RecordKind.setting, Record.client_id == "me", Record.deleted.is_(False)
        )
    )
    return {row.user_id for row in rows if (row.payload or {}).get(f"notify.{kind}") is False}


async def send(session: AsyncSession, user_ids: list[uuid.UUID], push: Push) -> Result:
    """Sends `push` to every phone of these people, except those who turned its kind off. Tokens Apple says are dead
    are deleted. Without an APNs key it only logs that it would have sent."""
    result = Result()
    muted = await _muted(session, user_ids, push.kind)
    wanted = [user_id for user_id in user_ids if user_id not in muted]
    devices = (await session.scalars(select(Device).where(Device.user_id.in_(wanted)))).all() if wanted else []
    if not devices:
        return result
    if not configured():
        log.info("push %s to %d device(s) not sent: APNs isn't set up (APNS_KEY_ID, APNS_KEY_PATH)", push.kind, len(devices))
        return result

    settings = get_settings()
    aps: dict = {"alert": {"title": push.title, "body": push.body}, "sound": "default", "thread-id": push.kind}
    body = {"aps": aps, "kind": push.kind, "route": push.route}
    headers = {
        "authorization": f"bearer {_token.get()}",
        "apns-topic": settings.apple_bundle_ids[0],
        "apns-push-type": "alert",
        "apns-priority": "10",
    }
    if push.collapse_id:
        headers["apns-collapse-id"] = push.collapse_id
    dead: list[str] = []
    for device in devices:
        if device.environment not in HOSTS:
            # Registration only takes sandbox or production (and the table checks it), but a row from before that
            # check could hold anything: skip it rather than fail everyone else's push.
            result.skipped += 1
            metrics.pushes.labels(environment="unknown", result="skipped").inc()
            log.warning("push %s skipped a device with an unknown APNs environment", push.kind)
            continue
        try:
            reply = await _client(device.environment).post(f"/3/device/{device.token}", json=body, headers=headers)
        except httpx.HTTPError as error:
            result.failed += 1
            metrics.pushes.labels(environment=device.environment, result="failed").inc()
            log.warning("push %s failed to reach APNs (%s): %s", push.kind, device.environment, type(error).__name__)
            continue
        if reply.status_code == 200:
            result.sent += 1
            metrics.pushes.labels(environment=device.environment, result="sent").inc()
            continue
        result.failed += 1
        metrics.pushes.labels(environment=device.environment, result="failed").inc()
        reason = reply.json().get("reason", "") if reply.content else ""
        if reply.status_code == 410 or reason in DEAD:
            dead.append(device.token)
        # The token itself is never logged.
        log.warning("push %s refused by APNs (%s): %s %s", push.kind, device.environment, reply.status_code, reason)
    if dead:
        await session.execute(delete(Device).where(Device.token.in_(dead)))
        await session.commit()
        result.removed = len(dead)
    log.info(
        "push %s: %d sent, %d failed, %d skipped, %d dead token(s) removed",
        push.kind,
        result.sent,
        result.failed,
        result.skipped,
        result.removed,
    )
    return result
