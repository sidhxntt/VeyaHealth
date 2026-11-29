# VeyaWell server

FastAPI backend for the VeyaWell iOS app. It handles accounts, sync and backup, reading lab reports and prescriptions, and Care+ answers. Local development runs entirely in Docker.

```
make up        # build and start Postgres, Redis, the API and the worker
open http://localhost:8000/docs
make test      # run the test suite inside Docker
```

Run every command from the repo root. `make help` there lists them, the app's and the backend's.

## What runs

| Service   | What it does                                                       | Port            |
|-----------|--------------------------------------------------------------------|-----------------|
| `api`     | FastAPI (uvicorn, reloads on save)                                 | 8000            |
| `worker`  | ARQ worker: reads uploaded documents (OCR → extraction)            | –               |
| `migrate` | Runs `alembic upgrade head` once, then exits; api and worker wait for it | –        |
| `db`      | Postgres 17 with the `veyawell` and `veyawell_test` databases      | 5433 on the host |
| `redis`   | Job queue and Care+ rate limits                                    | –               |
| `adminer` | Database browser, only with `make tools` (server `db`, user and password `veyawell`) | 8080 |

`app/`, `migrations/` and `tests/` are mounted into the containers, so code changes take effect without a rebuild. Rebuild (`make deps`) only after changing dependencies.

## Stack

Python 3.13, FastAPI, SQLAlchemy 2 (async, asyncpg), Alembic, Pydantic v2, ARQ + Redis, Tesseract + pdfplumber/pypdfium2 for documents, the Anthropic Messages API for Care+, uv for dependencies, ruff, and pytest.

```
app/
  main.py            app factory, CORS, request logging (never logs bodies)
  config.py          settings from env / .env
  db.py              engine, session, base model
  models/            User, Identity, RefreshToken, Record, Document
  schemas/           request/response models
  api/routes/        auth, me, sync, documents, care, health
  services/          accounts, sync, storage, llm, care, ratelimit, jobs
  services/documents ocr → extract → pipeline
  security/          tokens (JWT), identity (Apple/Google), crypto (Fernet)
  worker.py          ARQ WorkerSettings
migrations/          Alembic (async)
tests/               pytest against real Postgres and Redis
```

## API

All `/v1` routes except sign-in need `Authorization: Bearer <access token>`.

**Accounts**

| Method | Path | |
|---|---|---|
| POST | `/v1/auth/apple` | `{identity_token, nonce?, name?, device_name?}` → token pair |
| POST | `/v1/auth/google` | `{id_token, device_name?}` → token pair |
| POST | `/v1/auth/dev` | `{email, name?}` → token pair. **Development only**, absent in production |
| POST | `/v1/auth/refresh` | `{refresh_token}` → new pair (the old refresh token stops working) |
| POST | `/v1/auth/sign-out` | `{refresh_token}` → 204, ends that device's session |
| GET / PATCH / DELETE | `/v1/me` | Profile; DELETE erases the account, all records and all stored files |

Access tokens last 15 minutes, refresh tokens 60 days. Refresh tokens rotate on every use. If an already-used refresh token is presented again (a sign it was stolen), the server revokes every token in that sign-in.

**Sync and backup**

| Method | Path | |
|---|---|---|
| POST | `/v1/sync/push` | `{changes: [{kind, id, updated_at, deleted?, payload?}]}` (≤500, payload ≤256 KB) |
| GET | `/v1/sync/pull?since=<cursor>&limit=&kind=` | Changes after the cursor, in order |

`kind` is one of: `profile, symptom_note, medical_document, medication, dose_log, personal_goal, goal_log, personal_challenge, challenge_log, workout_plan, workout_log, score_snapshot, cycle_entry, mens_log, mind_log, setting, metric_day, metrics`.

`metric_day` (id `2026-11-17`: `sleep` hours, `steps`, `restingHeartRate`) and `metrics` (id `today`: the Daily Metrics detail) are the watch numbers. Only the demo seed writes them until the app reads Apple Health; the app treats them as read-only.

**Documents**

| Method | Path | |
|---|---|---|
| POST | `/v1/documents` | multipart `kind` (`lab_report`/`prescription`), `client_id`, `file` (JPEG, PNG, HEIC, PDF; ≤15 MB) → 202, `status: processing` |
| GET | `/v1/documents` · `/v1/documents/{id}` | Status and `extracted` (title, issuer, date, category, results / items) |
| GET | `/v1/documents/{id}/file` | The original file |
| POST | `/v1/documents/{id}/retry` | Read a failed document again |
| DELETE | `/v1/documents/{id}` | Deletes the record and the file |

Poll `GET /v1/documents/{id}` until `status` is `ready` or `failed`.

**Care+**

| Method | Path | |
|---|---|---|
| POST | `/v1/care/answer` | `{question, topic?, profile?, history?, region?}` → `{answer, safety, model}` |
| POST | `/v1/care/answer/stream` | Same, streamed as SSE: `delta` events, then `done` (with `safety`) or `error` |
| POST | `/v1/care/take` | `{topic, profile?}` → a short take for one topic |
| POST | `/v1/care/ideas` | `{kind: goals\|checks\|challenges, area?, profile?, count?}` → `{ideas}` |

`profile` is the Health Profile as text, built on the device (the same text the app's own Care+ uses), so answers are grounded in the person's records without the server having to interpret every record kind. Each user is limited to 20 Care+ requests per minute.

**Health:** `GET /health` (process up) and `GET /health/ready` (database and Redis reachable).

## How sync works

- Every record the app stores is one row: `(user, kind, id)` with an encrypted JSON payload. The server does not need to understand payloads, so new app fields need no server change.
- **Newest edit wins**, judged by the device's `updated_at`. An older change is rejected, and the response includes the server's current copy so the device can take it.
- Deletions are tombstones (`deleted: true`) so they reach other devices.
- Each accepted change gets the next number from a Postgres sequence. A device keeps the last `cursor` it saw and pulls `since` it, page by page, while `has_more` is true.
- The app's loop (`client/Sources/VeyaWell/Sync/SyncEngine.swift`): push local changes → pull since the cursor → apply → save the cursor. It pushes a moment after any save, and pushes then pulls when the app comes back to the foreground.
- Each SwiftData model has a `syncID` (the record id), and its payload is its stored properties by name. Logs point at their parent's `syncID` (`medication`, `goal`, `challenge`, `plan`). The profile and settings in UserDefaults are the `profile` and `setting` records, id `me`.
- Document pages go through `/v1/documents`, one upload per page, named `<fileID>-<page>` in `client_id`.

## Demo data

`make up` seeds one account the simulator signs into: `demo@veyawell.app` (the app's sign-in buttons use the development sign-in for it). It has everything the app shows: symptom notes, lab reports and prescriptions with their pages, medicines and a week of doses, goals and checks, running and past challenges, the profile and settings, 461 days of watch numbers, and My Fitness: six months of food (1,500–1,900 kcal days of Indian home food, logged meal by meal, every day of the last 45), weigh-ins from 84 kg down to about 78, two workout plans with their sessions, four fitness goals and checks, three fitness challenges (Log Every Meal passed; No Fried Food and Push-Up Ladder running), a recipe, and My Fitness on in the profile with the Lean Plate diet plan.

- The records are in `app/seed/demo.json`, exactly as the app syncs them. Dates in it are relative to its `anchor` day: seeding moves them forward by the days since, so "two days ago" stays two days ago.
- Document pages are drawn when seeding, from each document's text (`app/seed/pages.py`). Watch numbers are worked out per date (`app/seed/metrics.py`), from 400 days back to 60 ahead. My Fitness is made the same way (`app/seed/fitness.py`): each record's id comes from its date, so seeding again only adds new days, and the food uses the app's own nutrition figures. `make seed-fitness` writes only those records (and fills in My Fitness in the profile and settings where it's missing), so it can be run on an account that's in use.
- `make up` adds only what's missing and leaves edits alone. `make seed` puts the account back exactly as the file has it; records that aren't in it become tombstones, so devices drop them on their next pull.
- To change the demo data, change it in the app, then `make seed-export` writes the account back to `demo.json`.
- `make wipe` empties the account but keeps the user, so the app shows an empty state on its next pull. `make seed` brings everything back.

## Privacy and encryption

- **Encrypted at rest.** Record payloads, extracted document data and uploaded files are encrypted with Fernet (AES-128-CBC + HMAC) before they reach Postgres or disk. A database dump or a copied volume holds ciphertext only. The server can decrypt (that is what lets it read documents and ground Care+), so this is "readable by the server, encrypted at rest", not end-to-end.
- **Key rotation.** `ENCRYPTION_KEYS` takes several keys, newest first. New data uses the first key, and older keys still decrypt.
- **No health data in logs.** Request logs carry method, path, status, timing and a request id; bodies, document text and answers are never logged.
- **Account deletion is real.** `DELETE /v1/me` removes the user, every record, every document row and every stored file.
- **Crisis safety.** A message that signals self-harm or suicide is answered by the server itself, with regional help lines, and is never sent to the model. Urgent physical symptoms (chest pain, stroke signs and similar) get an emergency note before the answer. Help lines are chosen by `region`: IN (default), US, CA, GB, IE, AU, otherwise 112.

## Configuration

Copy `.env.example` to `.env` (`make env`, which `make up` does for you). For development, every value can stay empty.

| Variable | Needed for |
|---|---|
| `JWT_SECRET` | Production. `make keys` prints one |
| `ENCRYPTION_KEYS` | Production. Development falls back to a built-in dev key |
| `APPLE_BUNDLE_IDS` | Sign in with Apple. Defaults to `com.invytt.veyawell` |
| `GOOGLE_CLIENT_IDS` | Google sign-in (the iOS OAuth client id). Empty turns it off |
| `ANTHROPIC_API_KEY` | Real Care+ answers and model-based document reading |
| `LLM_MODEL` | Defaults to `claude-sonnet-5-5` |

**Without an API key**, an offline stand-in answers Care+ with a clearly labelled general reply, and documents are read with rules (lab lines of the form `test value unit low - high`, and drug lines with strength, frequency and days). That is enough to build and test the app end to end.

In production (`ENV=production`) the server refuses to start without `JWT_SECRET` and `ENCRYPTION_KEYS`, and `/docs` and `/v1/auth/dev` are switched off.

**Sign in with Apple:** the app sends Apple's `identityToken` plus the raw `nonce` it hashed into the request. The server checks Apple's signature (JWKS), issuer, audience (`APPLE_BUNDLE_IDS`), expiry and nonce.
**Google:** the app sends the ID token. The server checks Google's signature, issuer and audience (`GOOGLE_CLIENT_IDS`).

## Migrations

```
make revision m="add reminders"   # autogenerate from model changes (or make migration name=add_reminders)
make migrate                       # apply
```

Review each generated file before committing it. Encrypted columns appear as `LargeBinary`.

## Tests

`make test` runs pytest in the api container against the `veyawell_test` database and Redis db 15. The tests use the `TEST_DATABASE_URL` and `TEST_REDIS_URL` variables and never the app's own database, because they drop and recreate every table. Documents are processed inline instead of through the worker, and the offline model stands in for Claude.

The tests cover the demo seed (every kind the app pulls, dates moved to today, pages drawn, edits kept, reset, wipe), sign-in (dev, Apple, Google with test keys), token rotation and reuse detection, account deletion, sync (newest wins, tombstones, paging, isolation between users, ciphertext in the database), document upload with real OCR of a rendered report, files encrypted on disk, Care+ grounding and history, crisis and urgent handling, streaming, rate limits, and health checks.

Pass pytest arguments with `make test args="-k sync -x"`.

To run the tests without Docker, use local Postgres and Redis, `uv sync`, then `uv run pytest`.
