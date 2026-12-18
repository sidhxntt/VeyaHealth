# Veya Health server

FastAPI backend for the Veya Health iOS app. It handles accounts, sync and backup, reading lab reports and prescriptions, and Care+ answers. Local development runs entirely in Docker.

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
| `worker`  | ARQ worker: reads uploaded documents (OCR → extraction) from their own queue, one per CPU; sends pushes (APNs) and cleans up nightly from the default queue; its own `/metrics` on 9464 inside the network | –  |
| `migrate` | Runs `alembic upgrade head` once, then exits; api and worker wait for it | –        |
| `db`      | Postgres 17 with the `veyahealth` and `veyahealth_test` databases      | 5433 on the host |
| `redis`   | Job queue, finished-job results (a week, for `/admin`) and rate limits | –           |
| `storage` | RustFS, a local stand-in for S3: the `veyahealth-documents` bucket (`storage-init` makes it). Console on 9001 (`veyahealth` / `veyahealth-secret`) | 9000, 9001 |
| `adminer` | Database browser, only with `make tools` (server `db`, user and password `veyahealth`) | 8080 |
| `prometheus`, `loki`, `alloy`, `grafana` | Only with `make observe`: metrics, logs and the "Veya Health" dashboard and alert rules | 9090, 3100, 12345, 3001 |

`app/`, `migrations/` and `tests/` are mounted into the containers, so code changes take effect without a rebuild. Rebuild (`make deps`) only after changing dependencies.

## Stack

Python 3.13, FastAPI, SQLAlchemy 2 (async, asyncpg), Alembic, Pydantic v2, ARQ + Redis, Tesseract + pdfplumber/pypdfium2 for documents, Anthropic's Python SDK for Care+ and document reading, boto3 (S3), sentry-sdk, prometheus-client, uv for dependencies, ruff, and pytest.

```
app/
  main.py            app factory: request ids, metrics, gzip, idempotency, production checks (never logs bodies)
  config.py          settings from env / .env
  db.py              engine, session, base model
  models/            User, Identity, RefreshToken, Record, Document, Device, AiUsage, IdempotencyKey
  schemas/           request/response models
  api/routes/        auth, me, sync, documents, care, devices, app_config, ops (/metrics, /admin), health
  api/idempotency.py Idempotency-Key on writes
  services/          accounts (sign-in, link, merge), sync, storage (S3 or disk), llm, care, usage, push, ratelimit, jobs
  observability/     logs (JSON, Loki), metrics (Prometheus), sentry
  services/documents ocr → extract → pipeline
  security/          tokens (JWT), identity (Apple/Google), apple (code exchange, revoke), crypto (Fernet)
  worker.py          ARQ WorkerSettings
migrations/          Alembic (async)
tests/               pytest against real Postgres and Redis
```

## API

All `/v1` routes except sign-in need `Authorization: Bearer <access token>`.

**Accounts**

| Method | Path | |
|---|---|---|
| POST | `/v1/auth/apple` | `{identity_token, nonce?, authorization_code?, name?, device_name?}` → token pair. The code is swapped for Apple's refresh token (kept encrypted, to revoke on delete) |
| POST | `/v1/auth/google` | `{id_token, nonce?, device_name?}` → token pair |
| POST | `/v1/auth/dev` | `{email, name?}` → token pair. **Development only**, absent in production |
| POST | `/v1/auth/refresh` | `{refresh_token}` → new pair (the old refresh token stops working) |
| POST | `/v1/auth/sign-out` | `{refresh_token}` → 204, ends that device's session |
| GET / PATCH / DELETE | `/v1/me` | Profile; DELETE revokes Sign in with Apple, then erases the account, all records and all stored files |
| POST | `/v1/me/link/apple` · `/v1/me/link/google` | `{identity_token, nonce, authorization_code?, merge?}` / `{id_token, nonce?, merge?}` → Me. Attaches that sign-in to this account. If it has its own account: 409 `{"detail": {"code": "apple_in_use"/"google_in_use", "message", "can_merge": true}}`; resend with `merge: true` to move that account into this one |
| GET | `/v1/app/config` | No sign-in needed. `{minimum_version, app_store_url, features: {care, document_reading}}`; counts app opens by `X-iOS-Version` for signed-in apps |

Sign-in endpoints allow 30 tries per 15 minutes per IP (the caller's real address only with `FORWARDED_ALLOW_IPS` set behind a proxy: see Production); linking, 30 per 15 minutes per person.

**Flood limits** (`app/api/limits.py`), per person, answered 429 with `Retry-After`: sync pushes 60 and pulls 120 a minute; document uploads and retries 120 a minute and 300 a day; other document requests 600 a minute (`SYNC_PUSHES_PER_MINUTE`, `SYNC_PULLS_PER_MINUTE`, `UPLOADS_PER_MINUTE`, `UPLOADS_PER_DAY`, `DOCUMENT_READS_PER_MINUTE`). Request bodies over the cap are refused with 413 before they're read: 2 MB for JSON (`MAX_BODY_MB`), 16 MB for a sync push (`MAX_SYNC_PUSH_MB`), 9 MB for Care+'s meal photo, `MAX_UPLOAD_MB` plus 1 MB for an upload. If Redis is down, every limit is counted in each API process instead (never switched off).

**Merging** (`services/accounts.py`): records move over (where both have one, this account's stays; a deletion here gives way to the other's live copy; every moved record gets a new cursor so other phones pull it), documents, phones and sign-ins move over, the other account's sessions end, and it's deleted.

**Idempotency-Key** on any signed-in POST, PUT, PATCH or DELETE except `/v1/sync/push` (safe to repeat by itself, so a key there is ignored): the first reply is stored (encrypted) for 24 hours and replayed for repeats with `Idempotent-Replay: true`; the same key still running is a 409 (`Retry-After: 5`); the same key for another request is a 400. A 5xx or a streamed reply frees the key. A key still marked as running after 5 minutes (the server stopped mid-request) is taken over by the next retry.

| POST | `/v1/devices` | `{token, environment: "sandbox"\|"production"}` → 201. Registers this phone for push; a token moves to whoever signed in on it last |
| DELETE | `/v1/devices/{token}` | 204. Stops pushes to this phone (sign out) |
| POST | `/v1/devices/test` | Sends yourself a push. **Development only** |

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

`profile` is the Health Profile as text, built on the device (the same text the app's own Care+ uses), so answers are grounded in the person's records without the server having to interpret every record kind.

Claude is called through Anthropic's SDK (`services/llm.py`): `claude-sonnet-5-5` (`LLM_MODEL`) at effort `low` (short chat replies), at least 2,000 `max_tokens` (thinking shares them with the reply), two automatic retries, and Anthropic's server-side fallback (`fallbacks: "default"`), so a declined question is answered by Anthropic's recommended fallback model. If both decline, Care+ says "I can't help with that one…". Limits per person: 20 requests a minute and `CARE_DAILY_TOKENS` tokens (in + out, default 200,000) a day in the person's own time zone (the app sends `X-Time-Zone`, an IANA name; without one, India time); past the daily cap it answers 429 ("Care+ has answered a lot today. Try again tomorrow.") until their midnight. The check and the count are one step: each question holds `CARE_HOLD_TOKENS` (6,000) while it's answered, so questions sent together can't all pass the cap; the hold becomes the real count afterwards, and a hold left by a request that never finished stops counting after 10 minutes. When two accounts merge, the merged-away account's counts are added to the kept one's. Each answer's tokens (and each document read by the model) are logged and added up in `ai_usage`. A crisis message is answered before any limit, even with Care+ switched off (`FEATURE_CARE=false` answers 503 otherwise).

**Health:** `GET /health` (process up) and `GET /health/ready` (database, Redis and document storage reachable; 503 when one isn't).

**When something is down:** the database unreachable → 503 "can't reach its database right now" with `Retry-After: 30` (logged, not sent to Sentry: the `/health/ready` alert covers it); Redis unreachable → anything that queues a job (an upload's reading, a push) answers 503 the same way and logs "job queue unavailable", and rate limits are counted per process. Both show in `veyahealth_unavailable_total`.

**For whoever runs it:** `GET /metrics` (Prometheus; `METRICS_TOKEN`), and `/admin` with `Authorization: Bearer <ADMIN_TOKEN>` (absent without it; every call logged): `GET /admin/jobs?state=failed|queued|completed`, `POST /admin/jobs/{id}/retry`, and `GET /admin/users/{id}` (sign-ins, live sessions, phones, records by kind, documents by state, Care+ tokens this week; never the records themselves).

## Keeping the server light

Most of Veya Health runs on the phone; the server's costs are Claude tokens, text recognition and sync requests.

- **Care+ prompts are cached.** The rules and the person's Health Profile go first in the system prompt with a cache
  point after them, and Anthropic keeps a second one at the end of the chat so far (`app/services/llm.py` › `System`).
  A follow-up, another chat or the next insight card reads them back at a tenth of the input price. The chat's topic
  and per-answer notes come after the cached part. The daily cap still counts every prompt token; the
  `veyahealth_care_tokens` metric has `cache_read` and `cache_write` series to check the cache is working.
- **A sync push is two statements**, however many records it carries: one upsert for all of them, and one read of
  the ones that lost to newer copies. Only the profile and settings (merged key by key) go one at a time.
- **Signed-in requests skip the database** for a minute after a check (`app/services/sessions.py`).
- **Document reading has its own queue**, so a burst of scans never holds up a push or the cleanup.
- The app pulls on coming back only when its last pull is 30 seconds old, and asks for `/v1/app/config` at most every
  five minutes.

## How sync works

- Every record the app stores is one row: `(user, kind, id)` with an encrypted JSON payload. The server does not need to understand payloads, so new app fields need no server change.
- **Newest edit wins**, judged by the device's `updated_at`. An older change is rejected, and the response includes the server's current copy so the device can take it.
- Deletions are tombstones (`deleted: true`) so they reach other devices.
- Each accepted change gets the next number from a Postgres sequence. A device keeps the last `cursor` it saw and pulls `since` it, page by page, while `has_more` is true.
- The app's loop (`client/Sources/VeyaHealth/Sync/SyncEngine.swift`): push local changes → pull since the cursor → apply → save the cursor. It pushes a moment after any save, and pushes then pulls when the app comes back to the foreground.
- Each SwiftData model has a `syncID` (the record id), and its payload is its stored properties by name. Logs point at their parent's `syncID` (`medication`, `goal`, `challenge`, `plan`). The profile and settings in UserDefaults are the `profile` and `setting` records, id `me`.
- Fields an app version doesn't know (a newer one wrote them) are kept from the pull and sent back underneath its own fields when it edits the record, so an older app never drops them (`SyncUnknown` in `client/Sources/VeyaHealth/Sync/SyncRecords.swift`).
- Document pages go through `/v1/documents`, one upload per page, named `<fileID>-<page>` in `client_id`.

## Demo data

`make up` seeds one account the simulator signs into: `demo@veyahealth.app` (debug builds of the app offer it as "Use the demo account", and `make dev` signs in to it). It has everything the app shows: symptom notes, lab reports and prescriptions with their pages, medicines and a week of doses, goals and checks, running and past challenges, the profile and settings, 461 days of watch numbers, and My Fitness: six months of food (1,500–1,900 kcal days of Indian home food, logged meal by meal, every day of the last 45), weigh-ins from 84 kg down to about 78, two workout plans with their sessions, four fitness goals and checks, three fitness challenges (Log Every Meal passed; No Fried Food and Push-Up Ladder running), a recipe, and My Fitness on in the profile with the Lean Plate diet plan.

- The records are in `app/seed/demo.json`, exactly as the app syncs them. Dates in it are relative to its `anchor` day: seeding moves them forward by the days since, so "two days ago" stays two days ago.
- Document pages are drawn when seeding, from each document's text (`app/seed/pages.py`). Watch numbers are worked out per date (`app/seed/metrics.py`), from 400 days back to 60 ahead. My Fitness is made the same way (`app/seed/fitness.py`): each record's id comes from its date, so seeding again only adds new days, and the food uses the app's own nutrition figures. `make seed-fitness` writes only those records (and fills in My Fitness in the profile and settings where it's missing), so it can be run on an account that's in use.
- `make up` adds only what's missing and leaves edits alone. `make seed` puts the account back exactly as the file has it; records that aren't in it become tombstones, so devices drop them on their next pull.
- To change the demo data, change it in the app, then `make seed-export` writes the account back to `demo.json`.
- `make wipe` empties the account but keeps the user, so the app shows an empty state on its next pull. `make seed` brings everything back.

## Privacy and encryption

- **Encrypted at rest.** Record payloads, extracted document data and uploaded files are encrypted with Fernet (AES-128-CBC + HMAC) before they reach Postgres or disk. A database dump or a copied volume holds ciphertext only. The server can decrypt (that is what lets it read documents and ground Care+), so this is "readable by the server, encrypted at rest", not end-to-end.
- **Key rotation.** `ENCRYPTION_KEYS` takes several keys, newest first. New data uses the first key, and older keys still decrypt. `make keys-check` (`python -m app.keycheck`) says which key reads the oldest and newest values of every encrypted column and document file; `ROTATE=1` (`--rotate`) re-encrypts everything with the first key so an older one can be retired. Neither prints a key. See Production › Encryption keys.
- **No health data in logs.** Request logs carry method, path, status, timing and a request id; bodies, document text and answers are never logged.
- **Account deletion is real.** `DELETE /v1/me` removes the user, every record, every document row and every stored file.
- **Crisis safety.** A message that signals self-harm or suicide is answered by the server itself, with regional help lines, and is never sent to the model. Urgent physical symptoms (chest pain, stroke signs and similar) get an emergency note before the answer. Help lines are chosen by `region`: IN (default), US, CA, GB, IE, AU, otherwise 112.

## Configuration

Copy `.env.example` to `.env` (`make env`, which `make up` does for you). For development, every value can stay empty.

| Variable | Needed for |
|---|---|
| `JWT_SECRET` | Production. `make keys` prints one |
| `ENCRYPTION_KEYS` | Production. Development falls back to a built-in dev key |
| `APPLE_BUNDLE_IDS` | Sign in with Apple. Defaults to `in.veyastudio.veyahealth` |
| `GOOGLE_CLIENT_IDS` | Google sign-in (the iOS OAuth client id). Empty turns it off |
| `APPLE_TEAM_ID`, `APPLE_SIGNIN_KEY_ID`, `APPLE_SIGNIN_KEY_PATH` | The Sign in with Apple key: swaps Apple's code at sign-in and revokes the sign-in when an account is deleted |
| `APNS_KEY_ID`, `APNS_KEY_PATH` | Push. Empty: pushes are written to the worker's log instead of sent |
| `APPLE_SIGNIN_KEY`, `APNS_KEY` | The same two keys as text (newlines as `\n`) instead of files, for a host that keeps secrets as variables (Railway) |
| `ANTHROPIC_API_KEY` | Real Care+ answers and model-based document reading |
| `LLM_MODEL`, `CARE_REQUESTS_PER_MINUTE`, `CARE_DAILY_TOKENS`, `CARE_HOLD_TOKENS` | Defaults `claude-sonnet-5-5`, 20, 200,000, 6,000 |
| `SYNC_PUSHES_PER_MINUTE`, `SYNC_PULLS_PER_MINUTE`, `UPLOADS_PER_MINUTE`, `UPLOADS_PER_DAY`, `DOCUMENT_READS_PER_MINUTE` | Flood limits per person. Defaults 60, 120, 120, 300, 600 |
| `MAX_BODY_MB`, `MAX_SYNC_PUSH_MB` | Largest request body (JSON, a sync push). Defaults 2, 16 |
| `SESSION_CACHE_SECONDS` | How long a signed-in request's check is kept in Redis (default 60; 0 checks the database every time). Signing out, revoking, renaming, merging and deleting clear it at once |
| `DOCUMENT_JOBS` | Documents the worker reads at once (default 0: one per CPU of its container, at most 4). Set it to the worker's vCPUs if the host gives no CPU quota |
| `FORWARDED_ALLOW_IPS` | Read by uvicorn, not the app: the proxy addresses whose `X-Forwarded-For` is believed (see Production) |
| `S3_BUCKET`, `S3_ENDPOINT`, `S3_REGION`, `S3_ACCESS_KEY`, `S3_SECRET_KEY` | Documents in S3 (compose sets RustFS; production: real S3, no endpoint). Empty bucket: local disk |
| `MIN_APP_VERSION`, `APP_STORE_URL` | Older apps show "Update Veya Health" |
| `FEATURE_CARE`, `FEATURE_DOCUMENT_READING` | Switch Care+ or model reading off without a release |
| `METRICS_TOKEN`, `METRICS_PORT` | Prometheus scraping (worker on 9464) |
| `ADMIN_TOKEN` | `/admin` (32+ characters) |
| `LOG_JSON`, `LOKI_URL`, `LOKI_USER`, `LOKI_TOKEN` | JSON log lines; pushing logs to Grafana Cloud Loki (Railway) |
| `SENTRY_DSN`, `SENTRY_ENVIRONMENT`, `SENTRY_RELEASE`, `SENTRY_TRACES_SAMPLE_RATE` | Error reports from the API and the worker |

**Without an API key**, an offline stand-in answers Care+ with a clearly labelled general reply, and documents are read with rules (lab lines of the form `test value unit low - high`, and drug lines with strength, frequency and days). That is enough to build and test the app end to end.

In production (`ENV=production`) the server refuses to start with the development `JWT_SECRET`, no `ENCRYPTION_KEYS`, no `ANTHROPIC_API_KEY`, `CORS_ORIGINS=*`, no `S3_BUCKET` or the local storage keys (`config.production_problems`), and `/docs`, `/metrics` (without a token) and `/v1/auth/dev` are switched off.

**Sign in with Apple:** the app sends Apple's `identityToken` plus the raw `nonce` it hashed into the request. The server checks Apple's signature (JWKS), issuer, audience (`APPLE_BUNDLE_IDS`), expiry and nonce.
**Google:** the app sends the ID token. The server checks Google's signature, issuer and audience (`GOOGLE_CLIENT_IDS`).

## Push notifications

1. The APNs key: developer.apple.com › Keys, Apple Push Notifications service. One key serves every app on the team
   (Veya Money's `SQKVGVMWY5` is used here). Save the .p8 in `secrets/` (git-ignored, mounted read-only into the
   containers).
2. In `.env`: `APNS_KEY_ID` and `APNS_KEY_PATH=secrets/AuthKey_XXXX.p8` (the team is `APPLE_TEAM_ID`, the topic the
   first of `APPLE_BUNDLE_IDS`). Then `make up`.
3. Check it: `docker compose exec -e PYTHONPATH=/app api python secrets/check-apple-keys.py` (APNs answers
   `BadDeviceToken` to its made-up token when the key is accepted).

How it works (`app/services/push.py`):
- The app registers its token after sign-in, whenever notifications are allowed (`POST /v1/devices`); simulator and
  Xcode builds as `sandbox`, TestFlight and App Store builds as `production`. Sign-out removes it; deleting the
  account removes every device with it.
- Anything that wants to notify queues `jobs.enqueue_push(user_ids, Push(...))`; the worker sends it over HTTP/2 with
  a token signed by the APNs key (remade every 50 minutes).
- A push never carries anything from someone's records: "Your document is ready", not what was read. Its `kind` has
  a switch in the app (`notify.<kind>` in the synced settings), which the server respects. Its `route` says what the
  app opens when it's tapped (`{"screen": "documents", "kind": "lab_report"}`).
- Apple's dead tokens (410, `BadDeviceToken`, `Unregistered`, `DeviceTokenNotForTopic`) are deleted. Tokens are never
  logged.

What sends one today:

| Kind | When | Says |
|---|---|---|
| `documents` | A document finished reading (its first page; the app uploads each page) | "Your document is ready" or "Couldn't read your document" |
| `test` | `POST /v1/devices/test` (development) | "Test from Veya Health" |

The phone schedules its own reminders (medicines, checks, challenges, cycle, men's health, the morning summary) and
they don't go through the server.

On the simulator, `make dev` launches with `-quietPush`: notifications are allowed quietly (provisional), so it
registers without the permission prompt and real sandbox pushes arrive in Notification Center.

## Observability

- **Logs:** one line per request with method, route pattern, status, time and request id; every reply carries `X-Request-Id` (the app's, or a new one), and the app logs it too, so a report matches the server's lines. JSON lines with `LOG_JSON` (on in production and `make observe`); `LOKI_URL`, `LOKI_USER`, `LOKI_TOKEN` also push them to Grafana Cloud Loki.
- **Metrics** (`app/observability/metrics.py`, names start `veyahealth_`): requests and latency by route, Care+ answers by outcome and tokens, documents read by result, pushes by environment and result, jobs by task and result, queue length, app opens by iOS version, and Python's process numbers. The API serves `/metrics`; the worker serves its own on 9464 (never published).
- **Locally:** `make observe` starts everything plus Prometheus, Loki, Alloy and Grafana, and opens the "Veya Health" dashboard and its alert rules on http://localhost:3001 (config in `ops/observability/`).
- **Live:** Grafana Cloud. `ops/grafana-cloud/config.alloy` runs Alloy next to the API and worker (its header lists the variables), or `ops/railway-alloy/` on Railway, where the API and worker push logs themselves (`LOKI_URL`). Import `ops/observability/grafana/dashboards/veyahealth.json`, and `ops/grafana-cloud/alert-rules.yaml` (Alerting › Alert rules › Import), then add a contact point and a Synthetics check on `/health/ready`.
- **Errors (Sentry):** off until `SENTRY_DSN` is set. Only 5xx and jobs out of retries are sent, tagged with the request id, route pattern and user id; `app/observability/sentry.py` strips bodies, headers, query strings, local variables and multi-line messages.
- **Backups:** `ops/railway-backup/` is a nightly Railway cron service: `pg_dump`, a restore check into a scratch database, upload to S3, 30 days kept.

## Production

`make image` builds the image (no dev dependencies). Run `alembic upgrade head` before each release. Run the API (`uvicorn app.main:app`) and the worker (`arq app.worker.WorkerSettings`) from the same image. Set `ENV=production`, `JWT_SECRET` and `ENCRYPTION_KEYS` (`make keys`), `ANTHROPIC_API_KEY`, S3 (`S3_BUCKET`, keys, no endpoint), the Apple keys (Sign in with Apple, APNs) as files or mounted secrets, `GOOGLE_CLIENT_IDS`, `METRICS_TOKEN`, `ADMIN_TOKEN` if you want /admin, `SENTRY_DSN` (and `GIT_SHA`), `FORWARDED_ALLOW_IPS`, and `MIN_APP_VERSION` / `APP_STORE_URL` when there's a release to point at.

**The proxy in front (`FORWARDED_ALLOW_IPS`).** The image runs uvicorn with `--proxy-headers`, so the caller's address comes from `X-Forwarded-For`, but only when the connection comes from an address in `FORWARDED_ALLOW_IPS` (uvicorn reads it; default `127.0.0.1`). Set it to the address or range your host's proxy connects from (your host's docs give it; a CIDR like `10.0.0.0/8` works). Left unset behind a proxy, every request looks like it comes from the proxy and the per-IP sign-in limit (30 per 15 minutes) is shared by everyone. Never `*`: uvicorn then believes the left-most address, which the caller can write. The API logs a warning at startup in production when it's unset or `*`.

**Encryption keys.** Lose `ENCRYPTION_KEYS` and every record, document reading and stored file is unreadable for good: database backups hold ciphertext only, and nothing on the server can recover the keys.
- Keep the keys outside the host: in a password manager (1Password or similar) under "Veya Health ENCRYPTION_KEYS", with every key ever used, newest first, and the date each was added. Not in the repo, not only in the host's variables, and never in the same place as the database backups.
- After setting or changing them, run `python -m app.keycheck` in the API container (`make keys-check` locally). It prints how many values each key reads and exits 1 if anything can't be read; it never prints a key. The API also logs this at startup ("encryption keys: … checked; read by key 1: …"), and in production refuses to start when the keys read none of the sampled data, so a wrong key set can't go live and write data nothing else can read.
- Rotating: make a key (`make keys`), save it in the password manager, put it first in `ENCRYPTION_KEYS` (`new,old`), deploy, and run the keys check. New data now uses it and old data still reads. To retire the old key, run `python -m app.keycheck --rotate` (re-encrypts every value and file the old key wrote; safe while the app runs), check that the report shows only key 1, wait a day (Idempotency-Key replies, which it skips, are gone by then), then remove the old key and run the check again. Keep the retired key in the password manager until the oldest database backup made before the rotation has expired (30 days).

### On Railway

The live backend is the `veya-health` project on Railway, and `.railway/railway.ts` at the repo root says what
it is: Postgres, Redis, two buckets (documents, nightly dumps), the API, the worker, the Alloy that sends
metrics to Grafana Cloud, and the backup cron. Change the file, not the dashboard:

```
npm install                 # once, for the Railway SDK the file imports
railway config plan         # what would change; changes nothing
railway config apply        # make it so
```

The API and the worker deploy from `main` on each push, build `server/Dockerfile`, and run the same image: the
API as uvicorn (the image listens on `$PORT`), the worker as `arq app.worker.WorkerSettings`. `alembic upgrade
head` runs as the API's pre-deploy command, so a migration that fails stops the release.

Secrets are never in the file: it says `preserve()`, and the values are set once and kept by Railway.

```
railway variable set --service api --skip-deploys "ANTHROPIC_API_KEY=..."
railway variable list --service api --json | python3 -c "import json,sys; print(*sorted(json.load(sys.stdin)))"
```

`railway variable list` on its own prints every value, keys included; the second line above lists the names only.

The .p8 keys are variables here, not files: `APPLE_SIGNIN_KEY` and `APNS_KEY` hold the key's text with `\n`
between the lines (`APPLE_SIGNIN_KEY_PATH` and `APNS_KEY_PATH` are for a machine that can mount a file).

**What to turn on** (each is built; nothing sends until it's set):
1. **Error tracking (Sentry).** Create a Python project for the API in the `veyastudios` org (one project serves the API and the worker: events are tagged by service); set `SENTRY_DSN` on the API and the worker (and `GIT_SHA`, or Railway's `RAILWAY_GIT_COMMIT_SHA` is used). For the app, paste the `veyahealth-ios` DSN into `SENTRY_DSN` in `client/project.yml`.
2. **Metrics, logs and alerts (Grafana Cloud).** On Railway: deploy `ops/railway-alloy/` as its own service with the variables in its `config.alloy` header (`API_METRICS_TARGET`, `WORKER_METRICS_TARGET`, `METRICS_TOKEN`, `GRAFANA_CLOUD_PROMETHEUS_URL`, `GRAFANA_CLOUD_PROMETHEUS_USER`, `GRAFANA_CLOUD_API_KEY`, `HEALTH_URL`), and set `LOKI_URL`, `LOKI_USER`, `LOKI_TOKEN` on the API and worker. Elsewhere: run `ops/grafana-cloud/config.alloy` beside them. Then import `ops/observability/grafana/dashboards/veyahealth.json` and `ops/grafana-cloud/alert-rules.yaml` (Alerting › Alert rules › Import), and add a contact point (email or Slack) for the alerts.
3. **Uptime.** A Grafana Cloud Synthetics HTTP check on `https://<api>/health/ready` every minute, alerting the same contact point (it answers 503 when Postgres, Redis or storage is down). `HEALTH_URL` in the Railway Alloy service also probes it.
4. **Database backups.** Deploy `ops/railway-backup/` as a Railway cron service (daily, e.g. `0 21 * * *`, 02:30 India time) with `DATABASE_URL`, `BUCKET` (a separate bucket from the documents one), `S3_ENDPOINT`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_DEFAULT_REGION` and `KEEP_DAYS` (30). Each run restores the dump into a scratch database before uploading it; `backup.sh` shows how to restore one. Document files are in S3: turn on versioning for the documents bucket so a deleted or overwritten file can be recovered.
5. **The app's address.** Set `VEYAHEALTH_API_URL: https://<api>` under `configs › release` in `client/project.yml`. An archive (`make ipa`) fails until it's an https address that isn't local, so a TestFlight build can't ship talking to http://localhost.

## Migrations

```
make revision m="add reminders"   # autogenerate from model changes (or make migration name=add_reminders)
make migrate                       # apply
```

Review each generated file before committing it. Encrypted columns appear as `LargeBinary`.

## Tests

`make test` runs pytest in the api container against the `veyahealth_test` database and Redis db 15. The tests use the `TEST_DATABASE_URL` and `TEST_REDIS_URL` variables and never the app's own database, because they drop and recreate every table. Documents are processed inline instead of through the worker, pushes are captured instead of queued, the offline model (or a fake SDK client) stands in for Claude, and the real Apple, APNs, Google, Sentry and admin keys from `.env` are blanked. Documents go to the RustFS bucket like in development.

The tests cover the demo seed (every kind the app pulls, dates moved to today, pages drawn, edits kept, reset, wipe), sign-in (dev, Apple, Google with test keys), token rotation and reuse detection, account deletion, sync (newest wins, tombstones, paging, isolation between users, ciphertext in the database), document upload with real OCR of a rendered report, files encrypted on disk, Care+ grounding and history, crisis and urgent handling, streaming, rate limits, the daily token cap and declined answers, how Claude is called through the SDK, push, linking and merging accounts, Apple code exchange and revoke, Idempotency-Key, the app config, metrics, /admin, the nightly cleanup, Sentry scrubbing, the production checks, health checks, and operations: limits with Redis down, a 503 when the queue or the database is down, sync and upload flood limits, oversized bodies, parallel Care+ questions at the cap, the cap in the person's time zone, usage carried over on a merge, a stuck Idempotency-Key taken over, the keys check and rotation, and pushes with an unknown APNs environment.

Pass pytest arguments with `make test args="-k sync -x"`.

To run the tests without Docker, use local Postgres and Redis, `uv sync`, then `uv run pytest`.
