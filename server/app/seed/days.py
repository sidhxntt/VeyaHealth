"""Dates in the seed, the way the app stores them (client/Sources/VeyaHealth/Models/Day.swift).

A log that belongs to a day (a dose, a challenge check-in, food, a workout) stores a day key: noon UTC of the
calendar date the person saw. It's the same date in every time zone, so it moves by whole UTC days. Everything
else is a moment ("createdAt", "takenAt"): it moves by whole days on the person's clock, so 9:00 stays 9:00 across
a daylight-saving change.

Older exports (demo.json) hold local midnight for day fields; `normalize` turns them into keys, the same rules
as the app's `Day.normalize(record:kind:)`."""

from datetime import UTC, date, datetime, time, timedelta
from typing import Any
from zoneinfo import ZoneInfo

# The demo person's zone.
TZ = ZoneInfo("Asia/Kolkata")

# Payload fields that are day keys, by kind (the app's `Day.stampFields`).
STAMP_FIELDS: dict[str, tuple[str, ...]] = {
    "medication": ("startDate",),
    "dose_log": ("day",),
    "goal_log": ("day",),
    "personal_challenge": ("startDate", "bonusRunStart"),
    "challenge_log": ("date",),
    "workout_plan": ("startDate",),
    "workout_log": ("day",),
    "score_snapshot": ("day",),
    "cycle_entry": ("day",),
}
# Fields that used to hold the moment something was logged and now hold its day (`Day.momentFields`).
MOMENT_FIELDS: dict[str, tuple[str, ...]] = {"food_entry": ("day",)}


def parse(text: str) -> datetime:
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def wire(moment: datetime) -> str:
    """As the app writes dates: "2026-11-15T12:00:00.000Z"."""
    moment = moment.astimezone(UTC)
    return moment.strftime("%Y-%m-%dT%H:%M:%S.") + f"{moment.microsecond // 1000:03d}Z"


def key(day: date) -> str:
    """The day key for a calendar date."""
    return wire(datetime.combine(day, time(12), UTC))


def is_key(moment: datetime) -> bool:
    moment = moment.astimezone(UTC)
    return (moment.hour, moment.minute, moment.second) == (12, 0, 0) and moment.microsecond < 1000


def _stamp(moment: datetime, tz: ZoneInfo) -> date:
    """The date an older day stamp stands for: local midnight in `tz`, or midnight in some other zone (any
    quarter hour), or else the date the moment falls on in `tz`."""
    local = moment.astimezone(tz)
    if local.time() == time(0):
        return local.date()
    utc = moment.astimezone(UTC)
    if utc.minute % 15 == 0 and utc.second == 0 and utc.microsecond < 1000:
        return (utc + timedelta(hours=12)).date()
    return local.date()


def normalize(kind: str, payload: dict, tz: ZoneInfo = TZ) -> dict:
    """The payload with its day fields as keys. A payload already in that form comes back unchanged."""
    out = dict(payload)
    for field in STAMP_FIELDS.get(kind, ()):
        value = payload.get(field)
        if isinstance(value, str):
            moment = parse(value)
            out[field] = value if is_key(moment) else key(_stamp(moment, tz))
    for field in MOMENT_FIELDS.get(kind, ()):
        value = payload.get(field)
        if isinstance(value, str):
            moment = parse(value)
            out[field] = value if is_key(moment) else key(moment.astimezone(tz).date())
    return out


def move(text: str, days: int, tz: ZoneInfo = TZ) -> str:
    """One date, `days` later: a key by whole UTC days; a moment by whole days on the clock in `tz`."""
    moment = parse(text)
    if is_key(moment):
        return wire(moment + timedelta(days=days))
    wall = moment.astimezone(tz).replace(tzinfo=None) + timedelta(days=days)
    return wire(wall.replace(tzinfo=tz))


def shift(value: Any, days: int, iso: Any, tz: ZoneInfo = TZ) -> Any:
    """Every date in a payload (strings matching `iso`), `days` later."""
    if isinstance(value, str) and iso.match(value):
        return move(value, days, tz)
    if isinstance(value, dict):
        return {k: shift(inner, days, iso, tz) for k, inner in value.items()}
    if isinstance(value, list):
        return [shift(inner, days, iso, tz) for inner in value]
    return value
