"""Prometheus metrics, for Grafana (locally `make observe`; live: Grafana Cloud through Alloy, see ops/).

Each process (API, worker) has its own registry with Python's process numbers (memory, CPU, garbage collection)
plus the ones below. Names start with `veyahealth_`. Labels never carry ids, names or anything from a record.
"""

import re

from prometheus_client import (
    CollectorRegistry,
    Counter,
    Gauge,
    Histogram,
    gc_collector,
    generate_latest,
    platform_collector,
    process_collector,
)
from prometheus_client.exposition import CONTENT_TYPE_LATEST

registry = CollectorRegistry()
process_collector.ProcessCollector(registry=registry)
platform_collector.PlatformCollector(registry=registry)
gc_collector.GCCollector(registry=registry)

CONTENT_TYPE = CONTENT_TYPE_LATEST

# ---------------------------------------------------------------- API

http_requests = Counter(
    "veyahealth_http_requests", "Requests answered, by route and status", ["method", "route", "status"], registry=registry
)
http_duration = Histogram(
    "veyahealth_http_request_duration_seconds",
    "Time to answer a request, by route",
    ["method", "route", "status"],
    buckets=(0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10, 30),
    registry=registry,
)
care_requests = Counter("veyahealth_care_requests", "Care+ answers from the server, by outcome", ["result"], registry=registry)
# `input` counts every prompt token; `cache_read` and `cache_write` are the parts of it read from and written to
# Claude's prompt cache (a read costs a tenth of an ordinary input token).
care_tokens = Counter("veyahealth_care_tokens", "Tokens Care+ used", ["direction"], registry=registry)
app_opens = Counter("veyahealth_app_opens", "Signed-in app launches and returns to the app, by iOS version", ["ios"], registry=registry)
limited = Counter("veyahealth_rate_limited", "Requests refused by a per-person limit, by what was limited", ["limit"], registry=registry)
ratelimit_fallbacks = Counter(
    "veyahealth_ratelimit_fallbacks", "Times Redis couldn't be reached and limits were counted in the process instead", registry=registry
)
too_large = Counter("veyahealth_request_too_large", "Requests refused for a body over the cap", registry=registry)
unavailable = Counter(
    "veyahealth_unavailable",
    "Requests answered 503 because the database or the job queue couldn't be reached",
    ["cause"],
    registry=registry,
)

# ---------------------------------------------------------------- worker

documents = Counter("veyahealth_documents", "Documents read, by kind and result", ["kind", "result"], registry=registry)
pushes = Counter(
    "veyahealth_push_notifications",
    "Push notifications sent to devices, by APNs environment and result",
    ["environment", "result"],
    registry=registry,
)
# `task`, not `job`: Prometheus's own `job` label (api, worker) would rename it to `exported_job`.
jobs = Counter("veyahealth_jobs", "Background jobs finished, by task and result", ["task", "result"], registry=registry)
queue_jobs = Gauge("veyahealth_queue_jobs", "Background jobs waiting, by queue (default, documents)", ["queue"], registry=registry)

# Every known series starts at 0, so dashboards show a line (not "no data") before the first event.
for _result in ("answered", "declined", "error", "offline"):
    care_requests.labels(result=_result)
for _direction in ("input", "output", "cache_read", "cache_write"):
    care_tokens.labels(direction=_direction)
for _kind in ("lab_report", "prescription"):
    for _result in ("ready", "failed"):
        documents.labels(kind=_kind, result=_result)
for _env in ("sandbox", "production"):
    for _result in ("sent", "failed"):
        pushes.labels(environment=_env, result=_result)
pushes.labels(environment="unknown", result="skipped")
for _limit in ("sync-push", "sync-pull", "uploads", "uploads-day", "documents-read"):
    limited.labels(limit=_limit)
for _cause in ("database", "queue"):
    unavailable.labels(cause=_cause)
for _queue in ("default", "documents"):
    queue_jobs.labels(queue=_queue)
for _job in ("process_document_job", "send_push_job", "cleanup_job"):
    for _result in ("completed", "failed"):
        jobs.labels(task=_job, result=_result)

_IOS = re.compile(r"^(\d{2})(?:\.(\d{1,2}))?(?:\.\d+)*$")


def ios_version(header: str | None) -> str:
    """The iOS version the app sends (`X-iOS-Version: 27.1`), as major.minor. Only plausible ones (iOS 18 to 40,
    minor up to 9) become labels, so a made-up header can't run up thousands of series."""
    if not header:
        return "unknown"
    match = _IOS.match(header.strip())
    if not match:
        return "other"
    major, minor = int(match.group(1)), int(match.group(2) or 0)
    return f"{major}.{minor}" if 18 <= major <= 40 and minor <= 9 else "other"


def render() -> bytes:
    return generate_latest(registry)
