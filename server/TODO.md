# Veya Health: what's left

The backend is complete and tested (`make test`), and the app is connected to it: everything the app shows comes from the backend, through the demo account that `make up` seeds. Everything below is what remains. Tags like `TODO(apple-signin)` match comments in the code, so `grep -rn "TODO(" server/app client/Sources` (from the repo root) finds each spot.

## 1. Needs from you (accounts and keys)

Each item works without the key and turns on once it's set in `.env` (then `docker compose restart api worker`).

- [ ] **Anthropic API key** → `ANTHROPIC_API_KEY`. Turns on real Care+ answers, takes and ideas (`/v1/care/*`) and model-based reading of scans. Without it the server answers with its labelled offline stand-in, reads scans with rules, and returns no ideas (the app then shows its built-in ones).
- [ ] **Apple Developer: App ID `in.veyastudio.veyahealth`**
  - [ ] Turn on the *Sign in with Apple* capability. `TODO(apple-signin)`
  - [ ] Turn on the *HealthKit* capability, for when the app reads Apple Health. `TODO(healthkit)`
- [x] **Google sign-in**: Google Cloud project `veyahealth-app`, consent screen Veya Health (scopes `openid email profile`),
  iOS client `462871911140-bgcjj5d79dv6no1igrh3fd1nli1fjhn9.apps.googleusercontent.com` in `GOOGLE_CLIENT_ID`
  (`client/project.yml`) and `GOOGLE_CLIENT_IDS` (`.env`; set it on the production host too). Set 4 Dec 2026.
  - [ ] Publish the consent screen (Audience › Publish app) before testers outside the test-user list sign in.

## 2. Backend: left as TODOs in the code

- [x] **Linking and merging accounts** (5 Dec 2026): `POST /v1/me/link/apple` and `/v1/me/link/google`, a 409 offering
  to merge, and `services/accounts.merge_accounts`. The app's Edit profile › Sign-in uses them.
- [ ] `TODO(page-reading)`:
  - The app uploads each page of a document to `/v1/documents` (`client_id` `<fileID>-<page>`), and every upload is read in the worker on its own. The app uses the first page's reading.
  - Store pages without reading them, or read a document's pages together.
- [x] **Revoking Sign in with Apple on delete** (5 Dec 2026): the app sends Apple's authorization code; the server swaps
  it for Apple's refresh token (kept encrypted on the identity) and revokes it on `DELETE /v1/me`. Key `QD3QDF4L4W`.
  Apple confirms the key only on the first real sign-in: check the API log for "apple code exchange failed".
- [x] **Push notifications** (4 Dec 2026): `devices` table, `/v1/devices`, the APNs sender in the worker
  (`app/services/push.py`), dead-token clean-up, the app's switches respected, and a push when a document has been
  read. Key: the team's APNs key `SQKVGVMWY5`. See README › Push notifications.
- [x] **Care+ on Anthropic's SDK, with a daily cap** (5 Dec 2026): effort low, server-side fallback, `CARE_DAILY_TOKENS`
  per person per day (India time), tokens logged and stored in `ai_usage`.
- [x] **Operations hardening** (5 Dec 2026): limits that hold with Redis down, 503s (not 500s) when the database or
  the job queue is down, per-person sync and upload flood limits, request body caps, the Care+ cap checked and held
  in one step, the cap's day in the person's time zone (`X-Time-Zone`), usage carried over on a merge, stuck
  Idempotency-Keys taken over after 5 minutes, unknown push environments skipped, and `make keys-check`.
- [x] **Everything else Veya Money's backend has** (5 Dec 2026): Sentry, Prometheus metrics (API and worker), JSON logs
  and Loki, request ids, `/admin`, `/v1/app/config` (minimum version, feature switches), Idempotency-Key, gzip,
  per-IP sign-in limits, the nightly cleanup, production checks, documents in S3 (RustFS locally), `make observe`
  (Grafana, Prometheus, Loki, Alloy), the Grafana Cloud and Railway ops files, the nightly backup, and CI.
- [x] `TODO(seed-dst)`: the seed writes day keys and moves moments by whole days on the person's clock (`app/seed/days.py`).

## 3. iOS app: connect it to the backend

The app is connected (`client/Sources/VeyaHealth/Sync/`):

- **API client:** base URL per build (simulator `http://localhost:8000`, phone `http://<Mac LAN IP>:8000` through `make phone`). It sends `Authorization: Bearer` and refreshes on a 401. If the session is gone (database reset), it signs in again and starts from the server's copy. The session is in the Keychain. FastAPI's `detail` errors become messages.
- **Sync:** the 14 SwiftData models (each with a `syncID`), the profile and the settings (including `onboarding.done`) push a moment after each save. The app pushes then pulls on launch and when it comes back to the foreground, from a stored cursor. A newer copy on the server wins over a rejected push. Problems show as a toast.
- **Document pages:** these go up and down through `/v1/documents`.
- **Watch numbers:** these come from the `metric_day` and `metrics` records (`MetricsData`).
- **Care+ and scans:** without Apple Intelligence, Care+ (answers, takes, ideas) and scan reading use the server (`CareServer`, `SyncEngine.readOnServer`).
- **Sign out and delete:** sign out pushes what's left and clears the device. Delete account calls `DELETE /v1/me` and clears the device only once that worked. Delete all my data syncs as deletions.
- **No sample data in the app:** `SampleData.swift` and the hardcoded metrics are gone.

Left, roughly in order:

- [x] **Sign in with Apple** (`Sync/AppleSignIn.swift`): a random nonce (its SHA-256 goes to Apple), then the identity token, the raw nonce, the name (first time only) and `device_name` go to `/v1/auth/apple`. The entitlement is in `project.yml`; the App ID needs the capability (section 1).
- [x] **Google sign-in** (`Sync/GoogleSignIn.swift`, no Google SDK): Google's page in `ASWebAuthenticationSession`, OAuth code + PKCE, then the `id_token` and its nonce go to `/v1/auth/google`, which checks the nonce. Works once `GOOGLE_CLIENT_ID` is set (section 1); until then the button says it isn't set up.
- [x] **Demo account in debug builds only**: "Use the demo account" on the sign-in screen and `-signInToDemo` (`make dev`). A saved session reopens the app at launch; one the server refuses goes back to sign-in.
- [ ] **Apple Health** `TODO(healthkit)`
  - Read sleep, steps, resting heart rate and today's detail on the device.
  - Push them as `metric_day` and `metrics` records, the shapes the app already reads.
  - Keep the seeded numbers for the demo account only.
- [ ] **Care+ chat from the server** `TODO(care-stream)`
  - Use `/v1/care/answer/stream` instead of `/v1/care/answer`.
  - Send the chat so far as `history`.
  - Show the reply's `safety` help lines.

## 4. Going live (parked)

- [ ] Hosting for the API and worker, managed Postgres and Redis, and an S3 bucket in ap-south-1. See README › Production for every setting; the server refuses to start with development ones.
- [ ] A domain with https. Set `VEYAHEALTH_API_URL` under `configs › release` in `client/project.yml` (an archive fails
  until it's an https address) and stop relying on `NSAllowsLocalNetworking`.
- [ ] `FORWARDED_ALLOW_IPS` on the API: the host's proxy range (README › Production), so per-IP sign-in limits see
  real callers.
- [ ] Save `ENCRYPTION_KEYS` in the password manager and run the keys check on the live API (README › Production ›
  Encryption keys).
- [ ] Turn on what's built, step by step in README › Production › What to turn on: the Sentry projects (API and `veyahealth-ios`), Grafana Cloud (dashboard, alert rules, a contact point, a Synthetics check on `/health/ready`), the Railway backup cron, and versioning on the documents bucket. CI (`.github/workflows/ci.yml`) runs on the next push.
- [ ] The demo seed and `/v1/auth/dev` are development only; both refuse to run in production.
- [ ] Terms and a full privacy policy reviewed by a lawyer: server sync and encryption, Anthropic for Care+ and scan reading, and the DPDP Act for health data. The in-app text is accurate but short.
