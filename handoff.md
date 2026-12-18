# Handoff: edge-case audit closed (18 Dec 2026, night)

Everything the earlier handoffs asked for is built, tested and done. The audit doc
(https://claude.ai/artifact/RgYqD4nXpEBZyQfh2zMu1i) has the final status: 57 of 59 findings fixed, M2 and D10 left
as they are by decision.

## State

- Branch `main`, nothing committed or pushed. Sid decides when to commit.
- `make build` succeeds. `make test-app`: 231 tests in 28 suites pass. `make test`: 173 pass. `make lint` is clean.
- Locally, the server tests ran with the storage container's host ports removed (another project held 9000).
- `test_keys_check_and_rotation` now uses whichever keys the environment sets, so it passes with `ENCRYPTION_KEYS` in
  `server/.env`.
- Never read or print `server/.env` or `server/secrets/*.p8`.

## Changed in the last round

- **The cloud session's six app edits** (Y8, M8, T5, V5 and three crisis patterns) built as written.
  - M8 was then capped: all challenges together take at most 14 of iOS's 64 notification places
    (`ChallengeReminders.sharedPlaces`).
- **T3**: `Birthday` stores the calendar date (10:00:00.5 UTC of the date, the half second marking the new form).
  Older values are converted once.
- **T6**: `AgeStopView` stops an under-18 account on a second iPhone. `OnboardingView` is not reused, because it
  rewrites height, weight and reminder settings.
- **D6**: a PDF with a password asks for it (`DocumentStore.openPDF`). Pages are drawn from the unlocked document.
- **Y5**: the store is moved aside only when damaged (`StoreFailure.classify`). Otherwise the app runs from memory
  with sync paused, and moves onto the store when the iPhone unlocks or the app returns (`ModelStore.reopen`).
- **M5**: a course remembers every break (`Medication.pauseTimes`, synced as `pauses`).
- **Profile and settings changed while nothing watched** (a paused launch) are measured against the server's copy
  at the next launch (`SyncEngine.watchFrom`).
- **Crisis screening**: four false alarms the old rules also had are let through:
  - "die my hair black";
  - "live on medicines";
  - "live with this acne";
  - "be around junk food".

  Each has a crisis neighbour in `shared/care-safety.json`. 356 ordinary health questions now give no crisis reply.

## Still needs a phone

- The new dialogs: another account signing in, a PDF password, the age stop.
- Medicine and challenge notifications.
- The midnight redraw.
- Moving off the in-memory store. With app lock on, Face ID may be asked twice when that happens on return to the
  app.

## Unbuilt edits from the cloud session (18 Dec, 22:50)

Three files were changed after the last `make build` and have not been compiled. Build and run `make test-app`, then
look at both screens on the simulator.

- `Views/Challenges/ChallengesHomeView.swift` `eyebrowLine`: "running" counts only challenges still going; ended ones
  waiting for their result to be seen are named as "N ended".
- `Views/Home/TodayGlanceView.swift` `challengesSection`: ended challenges with an unseen result get a row ("Ended ·
  see your result") and the status "N ended", so it no longer says "No challenge running" beside them.
- `Views/Challenges/ChallengeSetupView.swift` `body`: the Continue button sits below the scrolling page instead of in
  a bottom inset the page scrolled under, and the page fades out above it. Check the keyboard step and the review
  step's status line.

Test data left in the simulator's demo account: a medicine (Atorvastatin, 11:00 PM) and a Quit Smoking challenge.


## UAT fixes from the cloud session (18 Dec, 23:35 to midnight): unbuilt Swift, tested server

Sixty-seven UAT findings were reported; this is what was changed for them. **Nothing here has been compiled.** The 38
source files and one test file below parse cleanly (tree-sitter), nothing more. Run `make build`, `make test-app` and
`make lint` first. Server: `make test` gave 175 passed and ruff was clean on these exact files (Postgres 16 in the
cloud, not 18).

### The one real bug found (worth reading the diff)

`MetricsData` could be left holding only a few of the demo's sample days, all in the future, and `day(_:)` fell
forward to the earliest of them. The simulator showed 6 February 2027's numbers (10,793 steps, 7h 0m, 60 bpm) as
today's and as every other day's, while `exactDay(.now)` was nil ("0 steps", dashes). Cause: Apple Health off calls
`forgetAppleHealth()`, which empties the samples, and nothing asks for them again; an ordinary pull only brings records
newer than the cursor, which is the handful of days each reseed adds at the far end.

- `Models/MetricsData.swift`: `day(_:)` never returns a day after today; `samplesWanted` (kept in the file),
  `needsSamples`, `samplesAsked()`.
- `Sync/SyncEngine.swift` `pull(in:)`: once a launch, when `needsSamples`, puts `metric_day` and `metrics` into
  `state.unknownKinds` so `pullLearnedKinds` fetches them from the start.
- Tests added in `HealthFitnessTests`: `aDayAheadNeverStandsInForToday`, and two lines in `samplesThenAppleHealth`.
- To see it fixed on the simulator: build, run, let it pull once. Today's steps should be the seed's value for the
  date (5,522 on 18 Dec), the same on Home, Today at a glance, Daily Metrics and Activity.

### Server (tested)

- `seed/metrics.py` `today_detail(today)`: today's detail made to agree with `day_values` (sleep, stages, nights,
  wake time, week and hourly steps, distance, resting heart rate) and the goal bars with the rings (Exercise 80%, not
  42%). `seed/__main__.py` uses it. Test: `test_todays_detail_agrees_with_the_daily_numbers`.
- `seed/fitness.py` `profile`: a missing weight, or the flat `END_KG` an earlier seed filled in, becomes the latest
  generated weigh-in.
- `seed/demo.json`: VLDL added to the Lipid Profile's results; Atorvastatin 10 mg given its 90 days (it was still
  "running" beside the 20 mg); Paracetamol's dose reads "as needed".
- `seed/pages.py`: "×" drawn as "x" (the built-in font has no such glyph), and a cell shrinks to fit its column.
- `services/care.py` `take`: the prompt keeps the take on its topic and never guesses a medicine as a cause.
- **Reseed (`make seed`) for the demo account to pick these up.**

### Swift, by finding

- Health Card (`Views/MyHealth/HealthCardView.swift`): unanswered allergies and conditions say "not set" / "Not
  recorded", never "No allergies"; the emergency side's medicine line takes up to five lines. Check it still fits the
  card with Women's or Men's Health rows showing.
- Light buttons on a photograph (white on white): `ChallengeDetailView` slip button, `ChallengeLoggerView` "See
  result", `WorkoutSessionView` "Mark as not done". The cause was a tone AsyncButton's rule doesn't catch
  (`Theme.solid`, `.white.opacity(0.8)`) with the photograph's cream as ink.
- A slip that ends a challenge asks twice, and the caption says so (`PersonalChallenge.slipEndsIt`,
  `LogTodaySheet`).
- Finishing a workout with some but not all exercises ticked asks once more (`WorkoutSessionView`).
- PHQ-9 result: with the self-harm answer, the help lines lead and the green "keep doing what helps" is not said
  (`MindTools`). Panic SOS no longer states "it isn't dangerous" (`MindSessions`).
- Water never shows an hourly figure past the day's end or above 1,000 ml an hour (`WaterView`); "even pace" label
  moved in from the glass's edge.
- Add medication: a strength starts empty, never a guessed 500 mg (`AddMedicationView.startAmount`).
- Medicines: "Late" after the first hour instead of "Due now" (`MedicationsHomeView.DoseSlot.dueLabel`); My Health's
  card says "2 late · next 11:00 PM" (`MyHealthView.medicinesLine`); Home's slide says "is late · was due"
  (`TodaySlide`); the detail row's time stays on one line; "None taken today" under "As needed".
- Today at a glance: goals say "Needs Apple Health" on samples; a logged mood counts as done so the ring's total
  doesn't shrink (`TodayPlanner`); the section title keeps its line; "+N more" on the prescribed list.
- Local reminders other than medicines are kept in Notification Centre when the app is in front
  (`PushNotifications.willPresent` returns `[.list]`). Needs a phone.
- Orbs: a second tap where the light was opens it (`BlurContexts`). Tools and symptom decks: a tap on the lifted
  card does what its pill does (`NoteDeckView`). Both need a finger.
- Waist: Men's Health and Edit profile fall back to the last weigh-in's waist; a weigh-in with a waist sets the
  profile's (`MensHealthView`, `ProfileEditSheet`, `FoodLog.addWeight`).
- Back from a challenge opened outside Personal Challenges no longer empties the path
  (`ContentView.popToChallenges`).
- Profile: the settings list keeps its scroll position (main page faded, not removed); Connections says when Apple
  Health is on but has shared nothing.
- Fitness History: steps labelled as samples, protein line leaves out today, the Training chart's weeks start on
  Monday (`PlottableValue.value(…, calendar:)` and `.stride(…, calendar:)`: check these two signatures compile).
- Small words: Care+ workout-plan take by week, "Symptoms are going well", "last one 12 days ago", "Kept so far",
  "Start a fitness challenge", "Nothing logged yet today", "kg to go, by trend", search placeholders, the men's check
  footnote, Thought check's status while the line is empty.
- Looks to judge on a phone: the toast now sits 52pt down, under the back-arrow row (`InlineAlert.ToastHost`); a
  64pt shade of the photograph behind the status bar on Home, My Health and My Fitness (`ContentView`); check-in
  answers on frosted white on Mind's scene, and a three-line minimum for the question (`MindTools`); stickers that
  land by themselves keep to a print's right edge (`ResultLoop.edgeSpot`); ruler marks fade before the edge
  (`ValueRuler`).

### Not changed

- Mind's status bar turning white: seen only after a dark full-screen tool (Panic SOS, Breathe) had been open, so it
  looks like `preferredColorScheme(.dark)` in `BreathKit` outliving its cover. Not patched blind.
- "Can't check yet" on a weekly-workouts check: the check's text wasn't captured, so the rule it misses is unknown.
- Health Profile's "Labs 11, Prescriptions 12" are connection counts, not documents: not a mismatch.
- Left as designed: floating bars over scrolling text, the mix of date formats, a sticker dragged onto Today's
  thought, the first tap after a result card flips.

### Test data still in the demo account on the simulator

Atorvastatin 500 mg (marked taken 18 Dec), a failed Quit Smoking challenge, Moong dal in 18 Dec's dinner, 250 ml of
water, mood "Good", a PHQ-9 of 1 with the self-harm answer (so Mind shows its support card), a men's check of 0.
`make seed` clears all of it.
