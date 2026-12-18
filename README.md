<p align="center">
  <img src="client/Sources/VeyaHealth/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="120" alt="Veya Health app icon">
</p>

<h1 align="center">Veya Health</h1>

<p align="center">
  A personal health companion for iPhone: your records, medicines, symptoms, cycle, mind and habits in one place,<br>
  with a health profile that connects them and Care+ to talk them through.
</p>

<p align="center">
  <img alt="iOS 18+" src="https://img.shields.io/badge/iOS-18%2B-000000?logo=apple&logoColor=white">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="SwiftUI" src="https://img.shields.io/badge/UI-SwiftUI-0A84FF">
  <img alt="SwiftData" src="https://img.shields.io/badge/storage-SwiftData-5E5CE6">
  <img alt="FastAPI" src="https://img.shields.io/badge/backend-FastAPI-009688?logo=fastapi&logoColor=white">
  <img alt="Python 3.13" src="https://img.shields.io/badge/Python-3.13-3776AB?logo=python&logoColor=white">
  <img alt="PostgreSQL 17" src="https://img.shields.io/badge/PostgreSQL-17-4169E1?logo=postgresql&logoColor=white">
  <img alt="Docker" src="https://img.shields.io/badge/dev-Docker-2496ED?logo=docker&logoColor=white">
</p>

---

## What it does

| Area | What you get |
|---|---|
| **Home** | Today at a glance, a carousel of what's due, and a board of 3D cards you can hold, drag and rearrange |
| **Health Profile** | An overall health score, and insights that connect your sleep, symptoms, medicines, lab results and mood |
| **Lab reports and prescriptions** | Scan paper with the camera or import photos. Results are read into structured values, with trends across reports |
| **Symptoms** | A notes registry for how you feel, with temperature and tags, and Care+ to ask about them |
| **Care+** | A health assistant grounded in your own profile. On-device Apple Intelligence first, the backend (Claude) when it isn't available. On the backend, crisis messages get regional help lines and never reach the model |
| **Medicines** | Schedules, reminders and a dose log, with plain-language notes on what each medicine does |
| **Goals and checks** | Personal health goals and the routine checks to go with them |
| **Challenges** | Habit challenges (quit smoking, digital detox, move every day) on a quest map, with streaks, protects and rewards |
| **Workouts** | Workout plans and guided sessions |
| **Daily metrics** | Sleep, steps and resting heart rate, with charts and stories |
| **Mind** | Mood logging, calm sessions and thought tools |
| **Women's and men's health** | Cycle tracking with predictions and a pregnancy guide; men's health logs |
| **Water** | A daily water goal you fill as you drink |
| **Health Card** | A flippable card with your key details and an emergency side |
| **History and reports** | Your timeline, and a PDF report to share with your doctor |
| **Privacy** | App lock, encrypted storage on the server, and real account deletion |

## How it's built

```
┌──────────────────────────────┐        sync, documents, Care+        ┌───────────────────────────────┐
│  client/  iOS app            │  ──────────────────────────────────▶ │  server/  FastAPI backend     │
│  SwiftUI · SwiftData         │                                      │  Postgres 17 · Redis · ARQ    │
│  score, insights, cycle,     │  ◀──────────────────────────────────  │  OCR (Tesseract) · Claude     │
│  goals, reports: on device   │        records pulled by cursor      │  encrypted at rest (Fernet)   │
└──────────────────────────────┘                                      └───────────────────────────────┘
```

- **A thick client.** About 95% of the code is the Swift app. The health score, cycle predictions, insights, goals, challenges and reports are all computed on the phone from SwiftData and work offline. See [Where the logic lives](DESIGN.md#where-the-logic-lives-a-thick-client).
- **A small, generic backend.** Every record syncs as `(kind, id, updated_at, payload)`: the newest edit wins, deletions are tombstones, and devices pull changes by cursor. New fields in the app need no server change.
- **Documents** are read by OCR, then by Claude, with rules as the fallback.
- **Encrypted at rest.** Record payloads, document results and files are encrypted before they reach the database or disk, and nothing health-related is logged. Deleting your account erases everything.

| | Stack |
|---|---|
| App | Swift 6, SwiftUI, SwiftData, FoundationModels (Apple Intelligence), VisionKit, PDFKit, [Lottie](https://github.com/airbnb/lottie-ios), [Inject](https://github.com/krzysztofzablocki/Inject) for hot reload. The Xcode project is generated with XcodeGen |
| Backend | Python 3.13, FastAPI, SQLAlchemy 2 (async), Alembic, Pydantic v2, ARQ, Tesseract, pdfplumber, the Anthropic API, uv, ruff, pytest |
| Infrastructure | Docker Compose (Postgres 17, Redis 7, API, worker) |

## Getting started

You need a Mac with Xcode 27, and Docker Desktop for the backend.

```sh
brew install xcodegen   # required: the Xcode project is generated from client/project.yml
brew install watchexec  # optional: instant reloads for `make watch` (it polls without it)

make up                 # start the backend and seed the demo account
make run                # build and open the app on the simulator
```

Everything the app shows comes from the backend, so start it with `make up` first. People sign in with Apple or Google; the session is kept in the Keychain, so the app reopens signed in. Debug builds also offer **Use the demo account** on the sign-in screen (the backend's development sign-in, `demo@veyahealth.app`, which doesn't exist in production), and `make dev` signs in to it for you. Google needs `GOOGLE_CLIENT_ID` set first (see `checklist.md`). `SyncEngine` then pulls its records into SwiftData and pushes every change back.

## Commands

Every command runs from the repo root. `make help` lists them all.

**App**

| Command | What it does |
|---|---|
| `make run` | Build, install and open on the simulator (default `iPhone 18 Pro`) |
| `make watch` | Rebuild and relaunch on every save in `Sources/` or `project.yml` |
| `make phone` | Build, install and open on a paired iPhone (USB or Wi-Fi) |
| `make build` | Build for the simulator only |
| `make generate` | Regenerate `VeyaHealth.xcodeproj` |
| `make simulators` / `make devices` | List simulators / paired devices |
| `make clean` | Remove build output and the generated project |
| `make dev` | Backend in Docker, then the app on the simulator signed in to the demo account (the default `make`) |
| `make prod` | The Release build on the simulator, freshly installed |
| `make test-app` | The app's unit tests |
| `make ipa` / `make upload` | An App Store build in `client/.build/export`, then to TestFlight |

Pick another simulator with `make run DEVICE="iPhone 17"`, or a specific phone with `make phone PHONE=<udid>`.

**Backend** (in Docker; details in [`server/README.md`](server/README.md))

| Command | What it does |
|---|---|
| `make up` | Start Postgres, Redis, document storage (RustFS), the API and the worker, and seed the demo account. API on http://localhost:8000, docs at `/docs` |
| `make observe` | Everything plus Grafana, Prometheus, Loki and Alloy: the Veya Health dashboard and alert rules on http://localhost:3001 |
| `make seed` | Put the demo account back exactly as `server/app/seed/demo.json` has it |
| `make seed-fitness` | Fill the demo account's My Fitness (six months of food, weigh-ins and workouts, fitness goals, challenges, a recipe, a diet plan), keeping everything else |
| `make wipe` | Empty the demo account but keep the user (`make seed` refills it) |
| `make test` | Run the backend tests |
| `make logs` / `make down` | Follow logs / stop (data is kept) |
| `make help` | List every command (deps, migrate, migration, lint, fmt, psql, sh, tools, reset, keys, seed-export, image, ...) |

## Project layout

```
.
├── client/                    iOS app
│   ├── project.yml            XcodeGen spec (the .xcodeproj is generated, not committed)
│   ├── Sources/VeyaHealth/
│   │   ├── App/               app entry and navigation gestures
│   │   ├── Design/            typography, colour, surfaces and the custom components
│   │   ├── Models/            SwiftData models and the on-device health logic
│   │   ├── Services/          document reading, Care+, reminders, app lock
│   │   ├── Sync/              API client and SyncEngine
│   │   ├── Views/             one folder per area (Home, Mind, Documents, ...)
│   │   └── Resources/         assets, Lottie illustrations, Info.plist
│   └── scripts/               simulator helpers, watch, SVG-to-Lottie conversion
├── server/                    FastAPI backend (app/, migrations/, tests/, docker-compose.yml)
├── DESIGN.md                  the design system and every screen's rules
└── Makefile                   every command, run from here
```

## Documentation

- [`DESIGN.md`](DESIGN.md): typography, colour, surfaces, components, motion, and each screen's design.
- [`server/README.md`](server/README.md): the backend's services, privacy model, configuration, demo data, migrations and tests.
- [`server/TODO.md`](server/TODO.md): what's left to build.
- [`docs/profile-rules.md`](docs/profile-rules.md): every Health Profile rule, the score and how findings are read against each other.
- [`docs/profile-questions.md`](docs/profile-questions.md): the 65 questions the Health Profile and Care+ are held to, with what's handled.
- [`docs/care-plus.md`](docs/care-plus.md): what Care+ is given, what it must say, and what leaves the phone.
- [`docs/disclaimers.md`](docs/disclaimers.md): every disclaimer and hard rule, word for word.
- [`docs/medical-knowledge.md`](docs/medical-knowledge.md): every medical fact in the code, for a doctor's review.
- [`docs/data-sources.md`](docs/data-sources.md): outside sources and their licences.

## Notes

- **Don't edit `VeyaHealth.xcodeproj`.** It's regenerated on every build. Add files under `client/Sources/VeyaHealth/` and change settings in `client/project.yml`.
- **Names.** People see "Veya Health"; the project, targets and scheme are VeyaHealth, the bundle ID is `in.veyastudio.veyahealth` and lowercase names (database, images) are `veyahealth`.
- **Design rules.** Text uses the `Typography` tokens app-wide, and illustrations are Lottie files shown with `LottieArt("Name")`. See [`DESIGN.md`](DESIGN.md).
- **Hot reload.** Views use Inject (`@ObserveInjection` + `.enableInjection()`). With InjectionIII running, saves swap in without a relaunch.
- **Signing on a phone.** Team `NQ55M2U74M`, automatic. Xcode needs an Apple ID on that team (Xcode › Settings › Accounts), or pass an App Store Connect key: `make phone ASC_KEY_ID=… ASC_ISSUER=…`.
- **Simulator window.** Xcode 27 has no Simulator.app; `make boot` opens DeviceHub instead.
- **A phone reaches the backend** at the Mac's LAN address, which `make phone` passes in for you.
- **Reading the app's logs.** The app logs to Apple's unified log (`App/Log.swift`) under the subsystem `in.veyastudio.veyahealth`, in the categories `sync`, `auth`, `push`, `network` and `app`. Network lines read like `GET /v1/documents/:id → 200 in 84 ms, request <id>`; the same request id is on the server's log line and in Sentry. On a phone: Console.app → the iPhone → filter `subsystem:in.veyastudio.veyahealth`. Simulator: `xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "in.veyastudio.veyahealth"'`. Logs never carry health data, names, emails or tokens.
- **Care+ safety phrases.** `shared/care-safety.json` is the list of phrases Care+ must screen as a crisis. Both test suites read it (`server/tests/test_care.py`, where Docker mounts it at `/app/shared`, and `client/Tests/VeyaHealthTests/CareSafetyTests.swift`), so the rules in `server/app/services/care.py` and `client/Sources/VeyaHealth/Services/CareSafety.swift` can't drift. Add a phrase there first, then make both sides pass.
- **Background refresh.** Background App Refresh (`in.veyastudio.veyahealth.reminders`) tops up medicine reminders and runs the checks every few hours; it doesn't run in the Simulator. Medicine reminders are time-sensitive: the App ID needs the Time Sensitive Notifications capability.
- **Privacy cover.** `-previewPrivacyCover` (debug builds) shows the screen-recording cover at launch. If an old white launch image ever shows on a simulator, erase it or reinstall the app.
- **App Store builds need the live server.** `make ipa` fails until `VEYAHEALTH_API_URL` under `configs › release` in `client/project.yml` is the live API's https address, so a build can never ship pointed at a laptop.
- **Crash reports (Sentry).** Off until a DSN is set: create the `veyahealth-ios` project in the `veyastudios` org and put its DSN in `SENTRY_DSN` in `client/project.yml`. Debug and simulator builds stay off unless `SENTRY_DEBUG_ENABLED` is `YES`. Scrubbing is stricter than Veya Money's: no screen names, no message text, URLs reduced to the route with ids replaced, the user is the account id alone (`App/Diagnostics.swift`). Release builds upload their dSYMs when `SENTRY_AUTH_TOKEN` (or `~/.sentryclirc`) is set and `sentry-cli` is installed.

## Status

Veya Health is in active development. The app and backend are connected end to end and run against a seeded demo account. Sign in with Apple and Google, push, account linking, Care+ on Anthropic's SDK with a daily cap, crash reports, metrics and dashboards are built. Still to come: hosting the backend (Railway), the Anthropic key, and reading Apple Health (sleep, steps and heart rate are sample numbers until then). The full list is in [`server/TODO.md`](server/TODO.md).
