# Veya Health API and worker. One image, two commands (see docker-compose.yml).
FROM python:3.13-slim AS base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PROJECT_ENVIRONMENT=/opt/venv \
    PATH="/opt/venv/bin:$PATH"

# Tesseract reads scanned reports; libgl/libglib are not needed (no OpenCV).
RUN apt-get update \
    && apt-get install -y --no-install-recommends tesseract-ocr tesseract-ocr-eng tesseract-ocr-hin curl \
    && rm -rf /var/lib/apt/lists/*

COPY --from=ghcr.io/astral-sh/uv:0.11 /uv /usr/local/bin/uv

WORKDIR /app

# Dependencies first so code changes don't reinstall them.
ARG UV_EXTRA=""
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-install-project ${UV_EXTRA}

COPY alembic.ini ./
COPY migrations ./migrations
COPY app ./app
COPY tests ./tests

RUN useradd --create-home --uid 10001 veyahealth \
    && mkdir -p /data/storage \
    && chown -R veyahealth:veyahealth /data /app
USER veyahealth

EXPOSE 8000
# PORT when the host sets one (Railway does), 8000 otherwise. `exec` keeps uvicorn as PID 1, so it still
# gets the stop signal.
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s CMD curl -fsS http://localhost:${PORT:-8000}/health || exit 1
CMD exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000} --proxy-headers
