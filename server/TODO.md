# VeyaWell: what's left

The backend is complete and tested (`make test`), and the app is connected to it: everything the app shows comes from the backend, through the demo account that `make up` seeds. Everything below is what remains. Tags like `TODO(apple-signin)` match comments in the code, so `grep -rn "TODO(" server/app client/Sources` (from the repo root) finds each spot.

## 1. Needs from you (accounts and keys)

Each item works without the key and turns on once it's set in `.env` (then `docker compose restart api worker`).

- [ ] **Anthropic API key** → `ANTHROPIC_API_KEY`. Turns on real Care+ answers, takes and ideas (`/v1/care/*`) and model-based reading of scans. Without it the server answers with its labelled offline stand-in, reads scans with rules, and returns no ideas (the app then shows its built-in ones).
- [ ] **Apple Developer: App ID `com.invytt.veyawell`**
  - [ ] Turn on the *Sign in with Apple* capability. `TODO(apple-signin)`
  - [ ] Turn on the *HealthKit* capability, for when the app reads Apple Health. `TODO(healthkit)`
- [ ] **Google sign-in** `TODO(google)`
  - Create an iOS OAuth client in Google Cloud Console and put its id in `GOOGLE_CLIENT_IDS`.
  - Or decide to drop the "Continue with Google" button.

## 2. Backend: left as TODOs in the code

- [ ] `TODO(link-accounts)`:
  - An account is found by provider and subject only, so the same person signing in with Apple and then Google ends up with two accounts.
  - Add `POST /v1/me/link/apple` and `/v1/me/link/google` to attach a sign-in to the current account.
- [ ] `TODO(page-reading)`:
  - The app uploads each page of a document to `/v1/documents` (`client_id` `<fileID>-<page>`), and every upload is read in the worker on its own. The app uses the first page's reading.
  - Store pages without reading them, or read a document's pages together.
- [ ] `TODO(care-usage)`: limit Care+ tokens per user per day, not just 20 requests a minute, and log how many tokens each request uses.
- [ ] `TODO(seed-dst)`: the demo seed moves dates by whole days in UTC. Right for India; around a daylight-saving change elsewhere, times land an hour off.

## 3. iOS app: connect it to the backend

The app is connected (`client/Sources/VeyaWell/Sync/`):

- **API client:** base URL per build (simulator `http://localhost:8000`, phone `http://<Mac LAN IP>:8000` through `make phone`). It sends `Authorization: Bearer` and refreshes on a 401. If the session is gone (database reset), it signs in again and starts from the server's copy. The session is in the Keychain. FastAPI's `detail` errors become messages.
- **Sync:** the 14 SwiftData models (each with a `syncID`), the profile and the settings (including `onboarding.done`) push a moment after each save. The app pushes then pulls on launch and when it comes back to the foreground, from a stored cursor. A newer copy on the server wins over a rejected push. Problems show as a toast.
- **Document pages:** these go up and down through `/v1/documents`.
- **Watch numbers:** these come from the `metric_day` and `metrics` records (`MetricsData`).
- **Care+ and scans:** without Apple Intelligence, Care+ (answers, takes, ideas) and scan reading use the server (`CareServer`, `SyncEngine.readOnServer`).
- **Sign out and delete:** sign out pushes what's left and clears the device. Delete account calls `DELETE /v1/me` and clears the device only once that worked. Delete all my data syncs as deletions.
- **No sample data in the app:** `SampleData.swift` and the hardcoded metrics are gone.

Left, roughly in order:

- [ ] **Sign in with Apple** (AuthenticationServices) `TODO(apple-signin)`
  - Make a random nonce and send its SHA-256 in the request.
  - Post `identity_token`, the raw `nonce`, the name (first time only) and `device_name` to `/v1/auth/apple`.
  - Add the capability to `project.yml` (entitlement `com.apple.developer.applesignin`).
  - Then take the dev sign-in out of `ContentView.signIn()` and `SyncEngine.demoEmail`. `/v1/auth/dev` doesn't exist in production, so the app can't ship before this.
- [ ] **Google sign-in** (GoogleSignIn SDK) `TODO(google)`: post `id_token` to `/v1/auth/google`. Or remove the button.
- [ ] **Apple Health** `TODO(healthkit)`
  - Read sleep, steps, resting heart rate and today's detail on the device.
  - Push them as `metric_day` and `metrics` records, the shapes the app already reads.
  - Keep the seeded numbers for the demo account only.
- [ ] **Care+ chat from the server** `TODO(care-stream)`
  - Use `/v1/care/answer/stream` instead of `/v1/care/answer`.
  - Send the chat so far as `history`.
  - Show the reply's `safety` help lines.

## 4. Going live (parked)

- [ ] Hosting for the API and worker, managed Postgres and Redis, and object storage instead of the local disk (`app/services/storage.py`). Set `ENV=production`, `JWT_SECRET` and `ENCRYPTION_KEYS` (`make keys`).
- [ ] A domain with https. Set the production `VeyaWellAPIURL` and stop relying on `NSAllowsLocalNetworking`.
- [ ] Backups, error tracking, uptime alerts, and tests on GitHub Actions.
- [ ] The demo seed and `/v1/auth/dev` are development only; both refuse to run in production.
- [ ] Terms and a full privacy policy reviewed by a lawyer: server sync and encryption, Anthropic for Care+ and scan reading, and the DPDP Act for health data. The in-app text is accurate but short.
