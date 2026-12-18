# The 65 questions

Updated 7 December 2026.

What a careful outsider would ask of a health profile that joins labs, sleep, medicines, steps and symptoms, and of
Care+, which answers from it. Question 1 is a real user's. Each row says what the app does today and which rule and
test cover it. This is the acceptance list: a change to the Health Profile or Care+ should move a row towards Handled.

Status:

- **Handled**: the code deals with it. A test is named where there is one.
- **Limited**: part of it is handled; the row says which part is not.
- **Not yet**: planned; see "Not built yet" in `docs/profile-rules.md`.
- **Deferred**: needs a doctor's review before it can be built.
- **Not checked**: the code that answers it has not been read yet.

Rules are in `docs/profile-rules.md`. Tests are in `client/Tests/VeyaHealthTests/ProfileRulesTests.swift` unless another file is named.

The user's question, word for word:

> Pulling labs, sleep, meds, steps, and symptoms into one profile is the hard part — most health apps keep those in
> separate silos. Care+ only helps if those signals can disagree with each other, not just average out. Curious how it
> handles a lab result that conflicts with what Apple Health is showing for sleep.

## Signals that disagree

| # | Question | Status | What the app does |
|---|---|---|---|
| 1 | **Labs against sleep.** A lab result that conflicts with what Apple Health shows for sleep. | Handled | `labs-sleep` reads tiredness notes, the related tests and recorded sleep, and names which way they point, including "these two records point different ways". Care+ is given the same finding. Tests: `tirednessPointsTheWayTheRecordsDo`, `shortSleepIsJudgedAgainstYourOwnUsual` |
| 2 | **Normal results as evidence.** Does a normal thyroid or iron count when I'm exhausted? | Handled | `labs-sleep` uses results in range ("your tests don't explain the tiredness"). From a note, Care+ is given the in-range results that relate to it (`HealthContext`) |
| 3 | **Felt against measured.** I log "barely slept"; Apple Health says eight hours. | Handled | `sleep-felt`: both can be true, and how you felt is the part to tell your doctor. Test: `aBadNightTheDeviceCalledFullIsNamed` |
| 4 | **Effort against outcome.** 10,000 steps a day and my cholesterol went up. | Handled | `effort-lab-`. Limited to heart and sugar reports. No unit test yet: the rule reads Daily Metrics directly |
| 5 | **Symptoms with nothing behind them.** Headaches for a month and everything else looks clean. | Handled | `unexplained-` says nothing in the records explains them. Test: `notesNothingExplainsAreSaidPlainly` |
| 6 | **The silent finding.** An out-of-range result when I feel fine and log nothing. | Handled | `lab-silent-` shows it and it lowers the score. Test: `anOutOfRangeResultNothingMentionsIsStillShown` |
| 7 | **Small signals that add up.** A few chest notes, a higher heart rate, an LDL just over range. | Limited | `group-` shows three or more findings about one area together. It states no urgency: that needs a doctor's review. Test: `findingsAboutTheSameAreaAreShownTogether` |
| 8 | **One metric against the rest.** Heart rate climbing with good sleep, good steps and no notes. | Not yet | Heart rate is only read against symptom days, smoking and the cycle |
| 9 | **Mood said two ways.** Good daily moods and a high check-in. | Handled | `mind-two-ways`. Test: `goodMoodTapsNextToAHighCheckInAreNamed` |
| 10 | **Sections that don't talk.** Do my food log and my HbA1c ever meet? | Not yet | Food, weight and workouts aren't in the links |

## Medicines

| # | Question | Status | What the app does |
|---|---|---|---|
| 11 | **Prescribed against taken.** An LDL that didn't move when I skipped half my doses. | Handled | `doses-lab-` reads the result with the doses logged. Not tracked is never read as not taken. Tests: `aResultIsReadWithTheDosesTaken`, `untrackedIsNeverReadAsNotTaken` |
| 12 | **Help and harm from one medicine.** Headaches easing while stomach notes climb. | Handled | `tradeoff-` shows them as one trade-off. Test: `oneMedicineTwoEffectsIsOneFinding` |
| 13 | **A medicine changing what a number means.** A lower heart rate on a beta blocker. | Not yet | Needs medicine facts from official labels (`docs/data-sources.md`) |
| 14 | **A medicine quietly moving a lab.** Metformin and B12 after years. | Limited | `rx-lab-` knows three pairs, by prescription category, and only looks 180 days after the start |
| 15 | **Two changes at once.** A medicine and more walking in the same fortnight. | Limited | `lab-steps-` says whether steps rose alongside. It doesn't say "can't tell" outright |
| 16 | **Two medicines at once.** Three start on one day; which gets the blame? | Not yet | Each prescription gets its own finding |
| 17 | **What a dose change means.** A step-up, or a sign it wasn't working? | Limited | Care+'s prompt says to give both readings. No rule |
| 18 | **After stopping.** Symptoms returning after a course ends. | Not yet | |
| 19 | **One medicine, two names.** The same molecule under two brands. | Not yet | Needs the India brand list (`docs/data-sources.md`) |
| 20 | **What isn't in the records.** The paracetamol, the supplements, the home remedies. | Limited | The Medical Disclaimer says the score can't see what isn't in the records. The app doesn't ask |
| 21 | **One clock for every medicine.** Two weeks for everything. | Deferred | Time-to-effect per medicine is a medical fact |
| 22 | **A symptom that came first.** Nausea a week before the prescription. | Limited | `rx-side-` compares before and after, so notes that were already there don't count as new. Care+'s prompt covers a note that doesn't fit a medicine's dates |
| 23 | **Allergy against prescription.** | Handled | `you-allergy-`: the one finding nothing can outvote. Limited by the short allergy-family list (`docs/medical-knowledge.md`) |

## Time

| # | Question | Status | What the app does |
|---|---|---|---|
| 24 | **Old data against new.** A five-month-old HbA1c next to this week's numbers. | Limited | Rules only read results from the last 180 days. A result's age isn't weighed inside that |
| 25 | **Report date against upload date.** A 2022 report scanned today. | Handled | A report is dated by its own date when it can be read, and trends go by it (`MedicalDocument.setDate`) |
| 26 | **Two points aren't a trend.** | Not yet | Two results are called better or worse |
| 27 | **Which day a night belongs to.** Night shifts, flights. | Limited | Days are calendar dates that survive time-zone changes (`Day`). A night worker's sleep is not handled specially |
| 28 | **An unusual week.** A fever week dragging the score for a month. | Not yet | |
| 29 | **Findings that outstay their welcome.** | Limited | Every rule has a window (14 to 180 days), so findings drop out. Nothing retires one early when the cause has passed |

## Trusting the data

| # | Question | Status | What the app does |
|---|---|---|---|
| 30 | **Missing against bad.** Four nights without my watch. | Limited | `labs-sleep` and `sleep-felt` read recorded nights only. The older sleep, steps and heart links still carry the last reading forward |
| 31 | **Two devices, two answers.** | Not checked | `Services/HealthReadings.swift` |
| 32 | **A misread document.** | Limited | An unsure medicine is marked and a value is kept only if the page's text backs it. An unsure reading weighs the same in the profile |
| 33 | **Different labs, different rulers.** | Not checked | |
| 34 | **Someone else's report.** | Handled | "This is someone else's report" takes it out of the profile (`documents.counted`) |
| 35 | **The same report twice.** | Handled | A copy is spotted and doesn't count (`MedicalDocument.isCopy`). Test: `DocumentsTests` |
| 36 | **Coincidence against pattern.** | Limited | Each rule has a least amount of data (`docs/profile-rules.md`). A card doesn't say how sure it is |
| 37 | **Connection worded as cause.** | Limited | New findings say "can't tell" and "both can be true". Older ones still say "that likely helped" |
| 38 | **Silence that looks like health.** | Not yet | The weekly number in Daily Metrics counts days without notes as good days. The Health Profile score doesn't |
| 39 | **Day one.** What is the score with nothing? | Limited | 72, and "How your score is built" says what it comes from. It doesn't say how little it is built on |
| 40 | **My corrections.** | Limited | The profile is rebuilt from the records each time. An earlier Care+ answer kept on a note isn't redone |

## The person behind the numbers

| # | Question | Status | What the app does |
|---|---|---|---|
| 41 | **My normal against the textbook's.** | Limited | `labs-sleep` judges sleep against the person's own usual. A check can watch heart rate against the usual. Labs use ranges |
| 42 | **Context that moves the goalposts.** A heart-rate alert in the second half of my cycle. | Limited | `you-her-cycle-heart` explains it. A heart-rate check still fires |
| 43 | **Ranges by age and sex.** | Limited | Women's and men's ranges for eight tests, PSA by age. Otherwise the report's own range |
| 44 | **Records against profile.** Sugar high twice, diabetes not listed. | Not yet | |
| 45 | **Living with a condition.** | Limited | A condition with its test in range is a helping finding. Out of range pulls the score down each time |
| 46 | **Not all movement is steps.** | Not yet | |
| 47 | **Things I told it once.** | Not yet | The profile is never re-asked |

## The score

| # | Question | Status | What the app does |
|---|---|---|---|
| 48 | **One number hiding one problem.** | Handled | `ScoreGuard`: never Excellent while a finding needs a look; Fair at most while a serious one stands. Test: `goodThingsNeverCancelAFindingThatNeedsALook` |
| 49 | **What the score hasn't seen.** | Not yet | |
| 50 | **Why it moved.** | Not yet | The history keeps each day's score and counts, not the finding that moved it |
| 51 | **One score everywhere.** | Limited | One Health Profile score on every screen (`CrossProfile.build`). The weekly number in Daily Metrics is no longer called "your overall score". Two phones: not checked |
| 52 | **Score against alerts.** | Limited | The score says when a finding is holding it. Checks alert on their own |

## Care+

| # | Question | Status | What the app does |
|---|---|---|---|
| 53 | **The assistant against the dashboard.** | Handled | Care+ is given the profile's findings first and told to explain them, never contradict them (`docs/care-plus.md`) |
| 54 | **What I say against what's recorded.** | Handled | Both prompts: say gently what the record shows and ask which is right |
| 55 | **What it's actually reading.** | Limited | The findings now sit at the top, so trimming a long profile can't cut them. Older records can still be cut, and the profile says when they were |
| 56 | **Phone against server.** | Limited | Both get the same findings and the same rules. The models differ |
| 57 | **Saying "I can't tell".** | Handled | The rules say it ("your records can't tell which"), and both prompts ask for it |
| 58 | **Useful without naming a medicine.** | Handled | Everyday self-care, and the doctor or pharmacist for medicines (`docs/disclaimers.md`) |
| 59 | **When to stop chatting.** | Deferred | A fixed list of urgent symptoms only. Urgency from combinations needs a doctor |
| 60 | **Remembering my explanations.** | Not yet | |
| 61 | **Closing the loop.** A retest that answers an earlier question. | Not yet | |
| 62 | **Goals against records.** | Not yet | |
| 63 | **News against my records.** | Limited | Care+ answers a story from the server's own copy and says when nothing in the records relates |
| 64 | **What reaches the doctor.** | Limited | The doctor report lists the findings to watch, and the reconciled ones come first. Unsure readings aren't marked in it |
| 65 | **One profile, one target.** How much leaves my phone? | Handled | Written down in `docs/care-plus.md` |

## Count

| Status | Questions |
|---|---|
| Handled | 1, 2, 3, 4, 5, 6, 9, 11, 12, 23, 25, 34, 35, 48, 53, 54, 57, 58, 65 (19) |
| Limited | 7, 14, 15, 17, 20, 22, 24, 27, 29, 30, 32, 36, 37, 39, 40, 41, 42, 43, 45, 51, 52, 55, 56, 63, 64 (25) |
| Not yet | 8, 10, 13, 16, 18, 19, 26, 28, 38, 44, 46, 47, 49, 50, 60, 61, 62 (17) |
| Deferred | 21, 59 (2) |
| Not checked | 31, 33 (2) |
