# Veya Health: road to TestFlight

VeyaWell becomes **Veya Health**. This list takes the app from where it is now (backend built and tested, app
connected to it through the demo account) to the same place as VeyaMoney: one set of `make` commands, signed
builds, a live backend and TestFlight. VeyaMoney (`../VeyaMoney`) is the reference for every item; the backend
stays Python (FastAPI), only the workflow is copied.

## 0. Decisions (settled 4 Dec 2026)

- [x] Bundle ID `in.veyastudio.veyahealth` (widgets and tests would be `.widgets` and `.tests`). The old
      `com.invytt.veyawell` App ID is dropped: a bundle ID can't be renamed.
- [x] People see **Veya Health**. The project, targets and scheme are `VeyaHealth`; lowercase names (database,
      images, links) are `veyahealth`, and links are `veyahealth://`.
- [x] Google sign-in the way VeyaMoney does it: no Google SDK, Google's page in `ASWebAuthenticationSession`
      with PKCE (port `VeyaMoney/client/Sources/VeyaMoney/Sync/GoogleSignIn.swift`).

## 1. Rename VeyaWell to Veya Health

- [x] `client/project.yml`: project name, target, `bundleIdPrefix: in.veyastudio`, `PRODUCT_BUNDLE_IDENTIFIER`,
      display name, entitlements path, `VeyaHealthAPIURL` / `VEYAHEALTH_API_URL`, usage strings.
- [x] `client/Makefile`: `PROJECT`, `SCHEME`, `BUNDLE_ID`, `VEYAHEALTH_API_URL`.
- [x] Folders and files: `Sources/VeyaHealth/`, `VeyaHealthApp.swift`, `VeyaHealth.entitlements`; delete the
      generated `VeyaWell.xcodeproj`.
- [x] Swift sources: in-app copy, Keychain service, HealthKit sync identifiers, User-Agent.
- [x] Server: package name, compose project, image, Postgres user and databases, token issuer, Apple bundle id,
      demo account email. The database name changes, so run `make reset` once (local data is reseeded).
- [x] Website (`web/`): copy, package name, site URL.
- [x] Docs: README, DESIGN.md, CLAUDE.md, server README and TODO.
- [x] Netlify site `veyawell` renamed to `veya-health` (https://veya-health.netlify.app). `veyahealth.netlify.app`
      belongs to another Netlify account whose page is also titled "Veya Health": worth a look before the App Store name.
- [x] GitHub repo `sidhxntt/VeyaWell` renamed to `VeyaHealth`, local `origin` updated, homepage set to the new site.
- [ ] Local folder `VeyaStudio/VeyaWell` renamed to `VeyaStudio/VeyaHealth` (last: it moves the working copy).
- [ ] Clean up: `backup-pre-2.0.tar.gz` (untracked) and `_to_delete/` (one committed file).

## 2. Make commands, as in VeyaMoney

- [x] Root `Makefile`: `make dev` (backend up, wait for `/health`, then the app signed in to the demo account
      with `-signInToDemo -skipLock`) and `make prod` (Release build against the live backend, freshly
      installed). Default goal `dev`. The demo account is seeded as onboarded, so `make dev` opens on Home.
- [x] `client/Makefile`:
  - [x] `LAUNCH_ARGS` and `FRESH` on install and launch.
  - [x] The `LOCKED` xcodebuild lock.
  - [x] `test-app`, with a `VeyaHealthTests` unit-test target in `project.yml` (food list tests to start).
  - [x] `ipa` and `upload`, with `scripts/ExportOptions.plist` and the build number bumped in `project.yml`. They
        need the App ID and an App Store profile named "Veya Health App Store" (section 3) before they can run.
  - [x] App Store Connect key defaults (`ASC_KEY_ID`, `ASC_ISSUER`).
- [x] `client/project.yml`: `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`, `ITSAppUsesNonExemptEncryption:
      false`, a launch screen colour, `CADisableMinimumFrameDurationOnPhone`, and a Release config with the
      live API URL and dSYMs. The live URL is a `TODO(live-api)` until section 6; `make prod` uses the local
      backend until then.
- [x] No white frame at launch: the root and the window carry the LaunchGround night (5 Dec 2026).
- [ ] `server/Makefile`: optional `observe` (Grafana, Prometheus, Loki), as VeyaMoney has.

## 3. Apple: signing and keys (team `NQ55M2U74M`)

- [x] App ID `in.veyastudio.veyahealth` (ID 7L98QTS392) with Sign in with Apple (primary App ID), HealthKit, Push
      Notifications and Associated Domains, registered with the App Store Connect API key on 4 Dec 2026.
- [x] App Store profile "Veya Health App Store" (Apple Distribution: Sanskar Mohanty, expires 14 Oct 2027), made with
      the same key and installed. `make ipa` builds a signed IPA (build 1).
- Note: siddhantg2002@gmail.com is a Developer on the team with no access to certificates, identifiers or profiles,
  so the portal steps (keys, the app record) need the account holder, sanskar.mohanty@gmail.com.
- [x] Sign in with Apple key `QD3QDF4L4W` for the Veya Health App ID, in `server/secrets/` (git-ignored, mounted
      read-only into the containers) and `server/.env` (`APPLE_TEAM_ID`, `APPLE_SIGNIN_KEY_ID`, `APPLE_SIGNIN_KEY_PATH`).
      `python3 secrets/check-apple-keys.py` checks the file; Apple can only confirm it on a real sign-in.
      The server needs it to revoke Apple sign-in when an account is deleted (App Store rule 5.1.1(v)).
- [x] APNs key: the team's `SQKVGVMWY5` (from VeyaMoney), in `server/secrets/` and `.env`. APNs accepts it for
      `in.veyastudio.veyahealth` in sandbox and production.
- [ ] App Store Connect: the app record (Sanskar makes it; the API can't), then `make upload`, TestFlight, and the App
      Privacy answers (health data).
- [x] A key check (`server/secrets/check-apple-keys.py`). VeyaMoney's `check-apple-keys.mjs` can't tell a good
      Sign in with Apple key from a bad one: `/auth/revoke` answers 200 to anything.
- [x] Google Cloud project `veyahealth-app` ("Veya Health", number 462871911140), made with gcloud on 4 Dec 2026 like
      `veyamoney-app`. Its owner is siddhantg2002@gmail.com.
- [x] Google Cloud: consent screen (Veya Health, External, in Testing, no logo so no review is needed) and the iOS
      client `462871911140-bgcjj5d79dv6no1igrh3fd1nli1fjhn9.apps.googleusercontent.com`, in `GOOGLE_CLIENT_ID`
      (`project.yml`) and `GOOGLE_CLIENT_IDS` (`server/.env`). Google accepts it (4 Dec 2026).
- [ ] Before TestFlight: Google Auth Platform › Audience › Publish app, so testers outside the test-user list can
      sign in with Google.
- [x] Sign in with Apple `TODO(apple-signin)`: port `Sync/AppleSignIn.swift` (nonce, identity token, name the
      first time) to `/v1/auth/apple`, and add the entitlement. Today both buttons use the dev sign-in, so the
      app can't ship before this.
- [x] Google sign-in `TODO(google)`: port `Sync/GoogleSignIn.swift` to `/v1/auth/google` (the server now checks its nonce).
      Works once `GOOGLE_CLIENT_ID` is set (section 3).
- [x] The demo account only in debug builds, behind "Use the demo account", as in VeyaMoney.
- [x] Account linking in Edit profile (`/v1/me/link/apple`, `/v1/me/link/google`), with merge.
- [ ] Apple Health `TODO(healthkit)`: sleep, steps and resting heart rate pushed as `metric_day` and `metrics`.
- [ ] Care+ streaming `TODO(care-stream)`: `/v1/care/answer/stream`, the chat so far as `history`, the `safety`
      help lines.
- [x] Ported from VeyaMoney (5 Dec 2026): `App/Log.swift` with network lines and request ids, `App/Diagnostics.swift`
      (Sentry, off until `SENTRY_DSN` is set, stricter scrubbing), `Resources/PrivacyInfo.xcprivacy`, `Sync/AppConfig.swift`
      (minimum version screen, feature switches), Idempotency-Key on every write. No offline cache: SwiftData is the
      local copy; the app now opens from it when the server can't be reached.
- [ ] Create the Sentry project `veyahealth-ios` (org `veyastudios`) and put its DSN in `SENTRY_DSN` (`client/project.yml`).
- [ ] App Store Connect's App Privacy answers must match `PrivacyInfo.xcprivacy`.
- [x] Push end to end (4 Dec 2026): `Sync/PushNotifications.swift` registers after sign-in once notifications are
      allowed, sends the token to `/v1/devices`, removes it on sign-out, and opens a tapped push's screen. The server
      sends "Your document is ready" when a document finishes reading; Profile › Notifications has a "Documents read"
      switch the server respects. Checked on the simulator: token registered, test and document pushes delivered by
      APNs sandbox. Not yet checked: a tap opening Lab Reports, and a real iPhone (production token, TestFlight).

## 5. Backend: left

- [x] `TODO(link-accounts)`: link and merge endpoints (5 Dec 2026).
- [x] `TODO(care-usage)`: `CARE_DAILY_TOKENS` per person per day, on Anthropic's SDK (5 Dec 2026).
- [ ] `TODO(page-reading)`: read a document's pages together.
- [ ] `TODO(seed-dst)`.
- [x] Revoke Apple sign-in on `DELETE /v1/me` `TODO(apple-revoke)`: the app sends Apple's authorization code, the
      server swaps it at `/auth/token` for a refresh token (stored encrypted), and revokes it on delete. The key is in.
- [x] Documents in S3 (RustFS locally) instead of the local disk (5 Dec 2026).
- [x] From VeyaMoney: Sentry, `/metrics`, `/admin`, `MIN_APP_VERSION`, feature switches, logs to Loki, Idempotency-Key, gzip, the nightly cleanup (5 Dec 2026).
- [x] Production guards: the server refuses to start in production with development settings (`config.production_problems`).
- [x] APNs and `/v1/devices` (see section 4).

## 6. Going live (Railway, as VeyaMoney)

- [x] Railway: the `veya-health` project, described in `.railway/railway.ts` — Postgres, Redis, two buckets, the API
      (migrations as its pre-deploy command), the worker, Alloy and the nightly backup (6 Dec 2026).
- [x] Production settings, set on the api and worker services. `ANTHROPIC_API_KEY` is Veya Money's for now: swap it
      for one of Veya Health's own.
- [x] The live API URL in the Release config of `project.yml`: https://api-production-45ff7119.up.railway.app
- [ ] Sentry projects in `veyastudios`: `veyahealth-ios` and the API.
- [x] GitHub Actions `ci.yml`: pytest and ruff in Docker, `pip-audit`, the website build (5 Dec 2026).
- [ ] Website: `/legal/terms` and `/legal/privacy` linked from the app; `.well-known/apple-app-site-association`
      if links should open the app.
- [ ] Grafana Cloud: import the dashboard and alert rules (`server/ops/`), add a contact point and an uptime check on
      `/health/ready`. Locally, `make observe` shows the same dashboard and rules.

## 7. App Review (health apps get extra scrutiny)

- [ ] Guidelines 5.1.1 and 5.1.3: health data never used for ads and never in iCloud; clear consent before data
      goes to the server and to Anthropic.
- [ ] Medical disclaimer in Care+ (in place), and delete account (built).
- [ ] Privacy policy and terms reviewed by a lawyer: DPDP Act, sync and encryption, Anthropic.
- [ ] A doctor reviews every row of `docs/medical-knowledge.md` (none is reviewed yet), and the parts of the app it lists
      as not swept. Before the App Store release, not TestFlight.
- [ ] The same lawyer reads `docs/disclaimers.md`: every disclaimer and hard rule, word for word.
- [ ] App Privacy answers match `docs/care-plus.md` › What leaves the phone; confirm how long Anthropic keeps API requests.
- [ ] Read `License.txt` in C-DAC's Common Drug Codes for India before using it for brand names (`docs/data-sources.md`).
- [ ] The website's legal pages share one "Updated" date (17 Nov 2026); the Medical Disclaimer changed on 7 Dec 2026.
- [ ] The rest of the 65 questions: `docs/profile-questions.md` (19 handled, 25 limited, 17 not yet, 2 deferred, 2 not checked).

## 8. From the edge-case audit (5 Dec 2026)

Built and tested: see DESIGN.md › Edge cases. Still needs you:
- [ ] Turn on **Time Sensitive Notifications** on the App ID (developer.apple.com, Sanskar); the App Store API can't. Then
      regenerate the "Veya Health App Store" profile (`make ipa` can't sign medicine reminders' entitlement until then).
- [x] `FORWARDED_ALLOW_IPS` on the API service, set to the private ranges Railway's edge reaches it from.
- [ ] Save `ENCRYPTION_KEYS` and `JWT_SECRET` (made on 6 Dec 2026, in the api service's variables) in the password
      manager; turn on versioning on the documents bucket. The backup bucket is made and a run is checked.
- [ ] Decisions: DPDP parental consent (the app refuses under-18s for now); drug-interaction checks (needs a clinical
      database); monthly, tapering and on-off medicine schedules; copper vs hormonal IUD; breastfeeding energy (ICMR
      600/520 kcal now, or IOM 330/400); the default emergency-number wording outside India; the same dose or weigh-in
      logged on two phones offline (both kept today); an undo for "Delete all my data"; screening Care+ idea lists and
      meal photos (not screened: no free text).
- [ ] On a real iPhone: the app-switcher cover, the screenshot toast, notification actions (Taken/Skip), the
      background refresh, Apple Health reading, Hindi OCR on a real Hindi prescription.
- [ ] Translating the app beyond English (the audit's "English only" row).
- [ ] `next` 15 pulls in a high-severity postcss advisory; the fix is Next 16 (breaking): plan the upgrade.
