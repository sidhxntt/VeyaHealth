# Health Profile rules

Updated 7 December 2026.

Every rule the Health Profile runs: what it reads, when it fires, how it moves the score, and how much data it needs
before it speaks. The code is `client/Sources/VeyaHealth/Models/CrossProfile.swift` (links between two sources) and
`Models/ProfileReconcile.swift` (findings read against each other). The in-app copy of this list is `ProfileRule.all`
in `Views/HealthProfile/ProfileExplainView.swift`.

## The principle: rules decide, Care+ explains

- A rule is fixed logic over the person's own records. The same records always give the same finding, and each rule has a test.
- The Health Profile's cards and Care+ read the same findings. Care+ is given them first and told to explain them, never to contradict them (`docs/care-plus.md`).
- A rule only compares a person's records with each other. It never diagnoses, never names a medicine to take, and never says how urgent something is.
- Any medical fact a rule relies on (which tests relate to tiredness, what a short night is) is listed in `docs/medical-knowledge.md` with its source and whether a doctor has reviewed it.

## What a finding is

Each finding (`CrossInsight`) has:

| Field | Meaning |
|---|---|
| `sources` | Which of Daily Metrics, Lab Reports, Prescriptions, Symptoms & mood it reads |
| `effect` | `helping`, `watch` or `neutral` |
| `weight` | 0 to 1: how much it moves the score. Points are `+8 × weight` (helping) or `-8 × weight` (watch) |
| `entities` | What it is about (`test:ldl`, `doc:<id>`, `cat:head`, `metric:sleep`, `mind:mood`), used to link findings |
| `usesSampleData` | It reads sleep, steps or heart rate. While those are sample numbers it is labelled "sample" and never counts |
| `reconciled` | It was made by reading findings against each other. These lead the list and Care+'s context |
| `serious` | Nothing can outvote it (see The score) |

Order shown: serious first, then reconciled, then by size of effect.

## The score

1. Add the points of every finding that counts. Findings on sample numbers never count.
2. `score = 72 + 26 × tanh(net ÷ 30)`, kept between 20 and 98. With nothing either way it is 72.
3. **The guard (`ScoreGuard`).** Good findings never cancel one that needs a look:
   - while any `watch` finding with weight 0.5 or more stands, the score is at most **84** (never Excellent);
   - while any `serious` finding stands, the score is at most **69** (Fair at most).
   - When the guard lowers the score, "How your score is built" says why (`CrossProfile.held`).
4. Bands: 85+ Excellent, 70 to 84 Good, 50 to 69 Fair, under 50 Needs attention.
5. When some findings help and others need watching, a line says the score is balancing them (`CrossProfile.disagreement`).

`serious` is one finding today: a prescribed medicine that matches a listed allergy. It needs no medical judgment. Adding
others (a result far out of range, say) is a medical decision and waits for a doctor's review.

The score counts how records connect. It is not a diagnosis or a measure of how healthy someone is, and the app says so
where the score is explained and in the Medical Disclaimer (`docs/disclaimers.md`).

Daily Metrics has its own weekly number (sleep, activity, symptom-free days, doses) in `HealthProfileEngine.score`. It is a
different number and is never called "your overall score".

## Findings read against each other (`ProfileReconcile.swift`)

Added 7 December 2026. "Q" is the question number in `docs/profile-questions.md`.

| Id | Q | Reads | Fires when | Says | Score |
|---|---|---|---|---|---|
| `labs-sleep` | 1, 2 | Tiredness notes, the newest result of every test that can show up as tiredness (last 180 days), sleep on recorded nights | 2+ tiredness notes in 30 days, at least one such test, 7+ recorded nights in the last 14 | One of four readings, below | watch 0.3 to 0.5 |
| `sleep-felt` | 3 | Notes that call the night bad, the reading for that night and the night before | 2+ such notes in 30 days where every reading is 7 hours or more | Both can be true; how you felt is the part to tell your doctor | neutral |
| `doses-lab-` | 11 | A panel tested before and after a prescription, the doses logged in Medicines in between | 10+ doses due, and under 70% logged, or 90%+ logged with no improvement | Whether the result can be read as a verdict on the medicine | watch 0.6, or neutral when it improved anyway |
| `effort-lab-` | 4 | A heart or sugar result against the one before it, steps between the two tests against the 30 days before | Result further out of range, tests 21+ days apart, steps up 10% or more | Walking more hasn't moved this number; ask what else could | watch 0.5 |
| `mind-two-ways` | 9 | Daily mood taps, the latest PHQ-9 or GAD-7 | 7+ taps in 30 days averaging 3.8 or more, and a check-in of 10 or more in the same 30 days | The check-in asks more; it's the one to take to your doctor | watch, 0 points |
| `lab-silent-` | 6 | The newest result of each test, last 180 days | It is out of range and no other finding mentions that test | Feeling fine doesn't settle it; show it to your doctor | watch 0.4 to 0.7 |
| `unexplained-` | 5 | Notes of one kind (head, chest, stomach, muscles and joints, skin, energy, sleep, mood) | 4+ in 30 days and no helping or watch finding about that kind | Nothing in your records explains them; tell your doctor as it is | watch 0.3 |
| `tradeoff-` | 12 | Findings that share a prescription | One helping and one to watch about the same prescription | Two sides of one medicine; tell your doctor both, don't stop it yourself | watch, 0 points |
| `group-` | 7 | Findings to watch, by the part of the body they are about | 3+ from at least 2 sources about one area; only the fullest area | Take all of them to the same appointment. No urgency is stated | watch, 0 points |

The four readings of `labs-sleep`:

| Tests | Sleep | Reading |
|---|---|---|
| In range | Short | "Your tests don't explain the tiredness, but your sleep might." The two records point different ways; a week at the usual sleep would show which matters |
| Out of range | Not short | "Sleep looks fine, so <test> is the better lead." Worth taking the result to the doctor |
| Out of range | Short | "Two possible reasons, and your records can't tell which." |
| In range | Not short | "Nothing in your records explains the tiredness yet." |

Definitions used above:

- **Short sleep**: the average of the recorded nights in the last 14 is under 6.5 hours, or 0.75 hours or more under the person's own usual. Usual is the average of recorded nights from 70 to 14 days ago when there are 14 or more of them; otherwise the sleep goal.
- **Recorded nights**: nights with a reading of their own. A night with none is left out, never filled in from the night before (`recordedSleep`).
- **The dose log** (`DoseCache`): doses due and logged as taken per medicine per day, for the last 180 days, not counting today. A prescription whose medicine isn't in Medicines gives no finding: not tracked is never read as not taken.
- **Tests that can show up as tiredness, and the area a test is about**: the existing table `symptomsFor(test:)`.
- **Zero-point findings** (`tradeoff-`, `group-`, `mind-two-ways`) restate findings that already count, so they add nothing to the score.

## Links between two sources (`CrossProfile.swift`)

These were in place before 7 December 2026. Weights are as in the code.

| Id | Reads | Fires when | Score |
|---|---|---|---|
| `lab-rx-` | A panel across two reports with a same-area prescription in between | Always, once both reports exist | helping (0.35 + 0.15 per test improved) when most improved, else watch 0.6 |
| `rx-lab-` | Tests a kind of medicine is known to affect, in a report up to 180 days after it started | The test is out of range | watch 0.7 |
| `lab-steps-` | A heart or diabetes panel that improved, steps between the tests against the 30 days before | Always | helping 0.5 when steps rose 5%+, else neutral |
| `rx-symptoms-` | Notes in the area a prescription treats, 14 days before and after | Fewer after (3+ days in), or more after (2+) | helping 0.4+, or watch 0.6 |
| `rx-side-` | Notes in an area the kind of medicine can cause, 14 days before and after, prescriptions up to 60 days old | 2+ after and more than before | watch 0.4 + 0.15 per note |
| `symptoms-sleep` | Sleep before symptom days against other nights, 28 days | 2+ symptom days | watch (gap × 1.5) when the gap is 0.25 h+, else neutral "unrelated" |
| `symptoms-heart` | Resting heart rate on symptom days against other days, 28 days | Gap of 1.5 bpm+ | watch (gap ÷ 5) |
| `lab-symptoms-` | Out-of-range results (last 180 days) and notes since in the areas they can affect | 2+ notes since | watch 0.3 + 0.1 per note |
| `rx-steps-` | Steps 30 days before and after a bones, heart or diabetes prescription | Change of 6%+ | helping or watch (change × 3) |
| `mind-sleep` | Mood after nights under 6.5 h against 7 h+, 30 days | 7+ mood days, difference 0.5+ | watch 0.35 |
| `mind-steps` | Mood on 8,000+ step days against under 5,000 | Difference 0.5+ | helping 0.3 |
| `mind-check-` | Latest PHQ-9, GAD-7 or Edinburgh check, 60 days | 10+ (Edinburgh 13+), or under 5 (Edinburgh under 10) | watch 0.7 (1.0 at 15+), or helping 0.25 |
| `mind-rx-` | Mood 30 days before a mood or sleep prescription against since, up to 120 days | 3+ days each side, change 0.5+ | helping 0.5 or watch 0.6 |
| `mind-lab-` | A low month or PHQ-9 of 10+, with TSH, vitamin D, B12, haemoglobin, ferritin or testosterone out of range | Both true | watch 0.5 |
| `mind-notes` | Head, stomach, tiredness or sleep notes on low-mood days, 30 days | 2+ low days and 2+ such notes | watch 0.3 |
| `mind-cycle`, `mind-alcohol`, `mind-men` | Mood before a period; alcohol most weeks with a low month; the men's signs check | See `ProfileRule.all` | watch 0.3, 0.3, 0.5 |
| `you-allergy-` | A current prescription item against listed medicine allergies, by name or family | A match | watch 1.0, **serious** |
| `you-untested-`, `you-stale-`, `you-in-range-`, `you-out-of-range-` | Diabetes, prediabetes, high cholesterol or thyroid in the profile against its tests | Always | watch 0.3 (no test), watch 0.35 (over 6 months), helping 0.6, watch 0.7 |
| `you-bp-` | High blood pressure in the profile against blood-pressure prescriptions | Always | helping 0.4, or neutral |
| `you-family-` | Family history of diabetes or heart disease against sugar or cholesterol results | A result exists | watch 0.6 when high, else helping 0.3 |
| `you-weight-labs` | BMI 25+ or a high waist with triglycerides, HbA1c or LDL above range | All true | watch 0.5 |
| `you-sleep-window` | Planned hours in bed against sleep over 14 days | Sleep times set | watch 0.4 when 0.75 h+ under, else helping 0.3 |
| `you-desk-steps` | A desk job against steps over 14 days | Desk job set | watch 0.4 under 7,000, else helping 0.3 |
| `you-smoking-heart` | Smoking against resting heart rate over 14 days | Smokes now | watch 0.6 over 72 bpm, else 0.4 |
| `you-injury-`, `you-migraine` | Injuries and migraine against notes | Matching notes | watch 0.3, 0.4 |
| `you-pregnancy-medicines` | Pregnancy with current prescriptions | Both | neutral |
| `you-her-...` | Symptoms around periods, heart rate across the cycle, heavy periods against iron, irregular cycles, haemoglobin in pregnancy, hot flushes against sleep | See `ProfileRule.all` | watch 0.3 to 0.7, helping 0.3 to 0.4, or neutral |
| `you-him-...` | Blood pressure against medicine, waist against sugar, PSA against age, night-time peeing against sleep, mood check-in, testosterone | See `ProfileRule.all` | watch 0.3 to 0.8, helping 0.2 to 0.4 |

## How sure a rule must be before it speaks

| Rule | Least data |
|---|---|
| `labs-sleep` | 2 notes, 1 related test in 180 days, 7 recorded nights in 14 |
| `sleep-felt` | 2 notes, a reading for each night |
| `doses-lab-` | 10 doses due in the window, the medicine tracked in Medicines |
| `effort-lab-` | 2 results of the same test 21+ days apart |
| `mind-two-ways` | 7 mood taps and a check-in, all in 30 days |
| `unexplained-` | 4 notes in 30 days |
| `group-` | 3 findings from 2 sources |

With no Daily Metrics at all, every rule that reads sleep, steps or heart rate is left out.

## What Care+ is given

The findings above go into Care+'s context straight after the first line, under "Findings the app has already checked:",
so a long profile never loses them off the end. From a symptom note, Care+ is also given results **in range** for tests
that relate to that kind of note. Details in `docs/care-plus.md`.

## Not built yet

| Planned | Q |
|---|---|
| Every sleep, steps and heart link reading recorded days only (today only the new rules do) | 30 |
| How many days of data each finding rests on, shown on its card; "what this score is built on" | 36, 39, 49 |
| Why the score moved since yesterday | 50 |
| A managed condition scoring as well managed over time; the weekly number not rewarding days with no notes | 38, 45 |
| A lab's age weighed against daily numbers; two results not called a trend | 24, 26 |
| Stopping a medicine as an event; a symptom that started before the medicine; findings that retire | 18, 22, 29 |
| Comparing heart rate and sleep with the person's own usual; cycle-aware heart checks | 8, 41, 42 |
| Food, weight and workouts in the links | 10, 46, 62 |
| Medicine facts from official labels, and one medicine under two brand names | 13, 14, 19 |

Deferred until a doctor reviews them: a clock per medicine (21) and urgency from combinations (59).

## Changing or adding a rule

1. Write the rule in `ProfileReconcile.swift` or `CrossProfile.swift`, with a pure function for its decision where possible.
2. Add it to `ProfileRule.all` so "How it's built" shows it.
3. Add its row here, and its question in `docs/profile-questions.md`.
4. Add a test in `client/Tests/VeyaHealthTests/ProfileRulesTests.swift`.
5. If it relies on a medical fact, add the fact to `docs/medical-knowledge.md` with its source.
6. If it shows new wording about health, check it against `docs/disclaimers.md`.
