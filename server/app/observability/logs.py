"""Where logs go: readable lines in development; one JSON object per line in production and for Loki
(`make observe`, LOG_JSON). With LOKI_URL, LOKI_USER and LOKI_TOKEN set they're also pushed to Grafana Cloud Loki,
labelled by service (api or worker), where no collector can read the container's output (Railway).

Never logged: bodies, health data, names, emails, tokens, device tokens. Requests log their method, route, status,
time and request id.
"""

import json
import logging
import os
import queue
import threading
import time
from contextvars import ContextVar

import httpx

from app.config import get_settings

# The current request's id, added to every line logged while answering it.
request_id: ContextVar[str | None] = ContextVar("request_id", default=None)

_RESERVED = set(logging.makeLogRecord({}).__dict__) | {"message", "asctime"}


class _RequestId(logging.Filter):
    def filter(self, record: logging.LogRecord) -> bool:
        if not getattr(record, "request_id", None):
            record.request_id = request_id.get()
        return True


class JsonFormatter(logging.Formatter):
    def __init__(self, service: str) -> None:
        super().__init__()
        self.service = service

    def format(self, record: logging.LogRecord) -> str:
        line: dict = {
            "time": self.formatTime(record, "%Y-%m-%dT%H:%M:%S") + f".{int(record.msecs):03d}Z",
            "level": record.levelname.lower(),
            "service": self.service,
            "logger": record.name,
            "msg": record.getMessage(),
        }
        for key, value in record.__dict__.items():
            if key not in _RESERVED and value is not None and not key.startswith("_"):
                line[key] = value
        if record.exc_info:
            line["error"] = self.formatException(record.exc_info)
        return json.dumps(line, default=str, ensure_ascii=False)


class LokiHandler(logging.Handler):
    """Pushes lines to Loki in batches from a background thread. A failed push never takes the app down: the line
    is still on stdout."""

    def __init__(self, url: str, user: str, token: str, labels: dict[str, str]) -> None:
        super().__init__()
        self.url = url.rstrip("/") + "/loki/api/v1/push"
        self.auth = (user, token)
        self.labels = labels
        self.lines: queue.Queue[tuple[str, str]] = queue.Queue(maxsize=10_000)
        threading.Thread(target=self._run, name="loki", daemon=True).start()

    def emit(self, record: logging.LogRecord) -> None:
        try:
            self.lines.put_nowait((str(time.time_ns()), self.format(record)))
        except queue.Full:
            pass

    def _run(self) -> None:
        with httpx.Client(timeout=10) as client:
            while True:
                batch = [self.lines.get()]
                while not self.lines.empty() and len(batch) < 500:
                    batch.append(self.lines.get_nowait())
                body = {"streams": [{"stream": self.labels, "values": [list(line) for line in batch]}]}
                try:
                    client.post(self.url, json=body, auth=self.auth)
                except httpx.HTTPError:
                    pass
                time.sleep(2)


def setup(service: str) -> None:
    """Called once at start-up by the API and the worker."""
    settings = get_settings()
    root = logging.getLogger()
    root.handlers.clear()
    root.setLevel(settings.log_level)
    console = logging.StreamHandler()
    if settings.json_logs:
        console.setFormatter(JsonFormatter(service))
    else:
        console.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(name)s %(message)s", "%H:%M:%S"))
    console.addFilter(_RequestId())
    root.addHandler(console)
    if settings.loki_url and settings.loki_user and settings.loki_token:
        # `app` as well as `service`: one Grafana Cloud stack holds more than one product's logs, and both
        # have an "api" and a "worker".
        labels = {
            "app": "veyahealth",
            "service": os.environ.get("RAILWAY_SERVICE_NAME") or service,
            "env": settings.env,
        }
        loki = LokiHandler(settings.loki_url, settings.loki_user, settings.loki_token, labels)
        loki.setFormatter(JsonFormatter(service))
        loki.addFilter(_RequestId())
        root.addHandler(loki)
    # httpx logs every request's URL at INFO, and an APNs URL holds the device token.
    logging.getLogger("httpx").setLevel(logging.WARNING)
    logging.getLogger("uvicorn.access").setLevel(logging.WARNING)
