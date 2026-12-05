"""Sentry error reports for the API and the worker. Off unless SENTRY_DSN is set.

What goes out: the error, its stack, and tags for the request id, the route pattern (never real ids) and the user
id. What never does: health data, names, emails, tokens, request bodies, headers, cookies or query strings.
`scrub_event` and `scrub_breadcrumb` enforce that on everything sent. Only unexpected errors are reported: a 5xx,
or a background job that has used up its retries.
"""

import os
import re
from typing import Any

import sentry_sdk

from app.config import get_settings

_SENSITIVE = re.compile(r"body|payload|cookie|authorization|token|query|data|email|name", re.IGNORECASE)


def init(service: str, **overrides: Any) -> bool:
    settings = get_settings()
    dsn = overrides.pop("dsn", None) or settings.sentry_dsn
    if not dsn:
        return False
    release = settings.sentry_release or os.environ.get("GIT_SHA") or os.environ.get("RAILWAY_GIT_COMMIT_SHA") or os.environ.get("RELEASE")
    sentry_sdk.init(
        dsn=dsn,
        environment=settings.sentry_environment or settings.env,
        release=release or None,
        traces_sample_rate=settings.sentry_traces_sample_rate or None,
        send_default_pii=False,
        include_local_variables=False,
        max_breadcrumbs=50,
        before_send=scrub_event,
        before_breadcrumb=scrub_breadcrumb,
        **overrides,
    )
    sentry_sdk.set_tag("service", service)
    return True


def report(error: BaseException, **tags: str) -> None:
    """An unexpected error, with tags (request id, route, job). No-op without Sentry."""
    if not sentry_sdk.get_client().is_active():
        return
    with sentry_sdk.new_scope() as scope:
        for key, value in tags.items():
            scope.set_tag(key, value)
        user_id = tags.get("user_id")
        if user_id:
            scope.set_user({"id": user_id})
        sentry_sdk.capture_exception(error)


def _strip_query(url: str) -> str:
    return re.split(r"[?#]", url, maxsplit=1)[0]


def scrub_event(event: dict, hint: dict | None = None) -> dict:
    """Keeps the error and its tags; drops request bodies, headers, cookies, query strings and anything personal."""
    request = event.get("request")
    if request:
        event["request"] = {"method": request.get("method"), "url": _strip_query(request.get("url") or "")}
    user = event.get("user") or {}
    event["user"] = {"id": str(user["id"])} if user.get("id") else None
    event.pop("extra", None)
    crumbs = event.get("breadcrumbs")
    if isinstance(crumbs, dict) and "values" in crumbs:
        crumbs["values"] = [kept for crumb in crumbs["values"] if (kept := scrub_breadcrumb(crumb)) is not None]
    for exception in (event.get("exception") or {}).get("values") or []:
        # Exception messages can quote what was being processed: keep the type and the last line only.
        value = exception.get("value")
        if value and "\n" in value:
            exception["value"] = value.strip().splitlines()[-1].strip()
        for frame in (exception.get("stacktrace") or {}).get("frames") or []:
            frame.pop("vars", None)
    return event


def scrub_breadcrumb(crumb: dict, hint: dict | None = None) -> dict | None:
    """Log lines go (they're in our own logs); anything carrying a body goes; URLs lose their query strings."""
    if crumb.get("category") in ("console", "log") or crumb.get("type") == "log":
        return None
    data = crumb.get("data")
    if isinstance(data, dict):
        if any("body" in key.lower() for key in data):
            return None
        kept = {}
        for key, value in data.items():
            if key == "url" and isinstance(value, str):
                kept[key] = _strip_query(value)
            elif not _SENSITIVE.search(key):
                kept[key] = value
        crumb["data"] = kept
    crumb.pop("message", None) if crumb.get("category") == "query" else None
    return crumb
