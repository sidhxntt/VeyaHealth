# Medical knowledge in the code

Updated 7 December 2026.

Every medical fact the app's rules rely on, in one place, so a doctor can review it in one sitting. A "fact" here is
anything the code assumes about medicine or the body: which tests relate to which symptoms, what counts as a short
night, where a threshold sits.

**No row has been reviewed by a doctor yet, and no row has a recorded source unless the Source column names one.** The
facts were written into the code as general knowledge and are worded carefully in the app ("can", "worth asking your
doctor"). Review is a `checklist.md` item before the App Store release.

How to use this file:

- A doctor marks each row **OK**, **Change** (with the correction) or **Remove**.
- A new medical fact goes here first, with its source, before it goes into code (`CLAUDE.md`).
- Facts about a medicine must come from an official label, never from memory (`docs/data-sources.md`).

## What the 7 December 2026 rules added

The findings read against each other (`Models/ProfileReconcile.swift`) add **no new medical facts**. They reuse the
tables and thresholds below. The only new numbers are about logging, not medicine:

| Number | Used for | Kind |
|---|---|---|
| Under 70% of doses logged | "Doses missed", in `doses-lab-` | A product choice about the dose log |
| 90% or more of doses logged | "Taken as prescribed", in `doses-lab-` | A product choice |
| Steps up 10% or more | "You moved more", in `effort-lab-` | A product choice |
| 0.75 hours under the person's own usual | "Short sleep" for that person | A product choice; the 6.5-hour line below is the medical one |
| 4 notes of one kind in 30 days | "Notes nothing explains" | A product choice |

A doctor may still want to look at these, since they decide when a finding is shown.

## Tests and the symptoms they can show up as

`CrossProfile.symptomsFor(test:)`. Used by `lab-symptoms-`, `labs-sleep`, `group-` and by what Care+ is given.

| Tests | Symptom areas | Source | Reviewed |
|---|---|---|---|
| Vitamin D, vitamin B12, haemoglobin, TSH, free T4, HbA1c, fasting glucose | Energy (tiredness), mood, sleep | None recorded | No |
| ALT, AST, bilirubin | Stomach, energy | None recorded | No |
| LDL, total cholesterol, triglycerides | Heart and chest | None recorded | No |

`mind-lab-` also treats TSH, vitamin D, vitamin B12, haemoglobin, ferritin and testosterone as results that can lower mood.

## What a kind of prescription treats, and can cause

`CrossProfile.treats(_:)` and `sideEffects(of:)`, by prescription category, not by medicine.

| Prescription for | Treats notes about | Can cause notes about | Source | Reviewed |
|---|---|---|---|---|
| Blood pressure | Heart and chest | Headache, tiredness | None recorded | No |
| Heart | Heart and chest | Muscles and joints, stomach | None recorded | No |
| Diabetes | Tiredness | Stomach | None recorded | No |
| Infection | Cold and flu; ear, nose and throat | Stomach, skin | None recorded | No |
| Allergy | Allergy, eyes, ear, nose and throat | Tiredness, sleep | None recorded | No |
| Mind | Mood, sleep | Sleep, stomach | None recorded | No |
| Bones | Muscles and joints | Stomach | None recorded | No |
| ENT, eyes, stomach, skin, women's health | Their own area | Nothing listed | None recorded | No |

## Tests a kind of medicine is known to affect

`CrossProfile.watchedTests(after:)`, used by `rx-lab-`.

| Prescription for | Tests watched afterwards | Source | Reviewed |
|---|---|---|---|
| Heart | ALT, AST | None recorded | No |
| Diabetes | Vitamin B12, creatinine | None recorded | No |
| Blood pressure | Creatinine, eGFR | None recorded | No |

## Medicine allergy families

`UserProfile.allergy(for:)`, used by `you-allergy-`, the one finding nothing can outvote.

| Listed allergy contains | Medicines matched | Source | Reviewed |
|---|---|---|---|
| penicillin | penicillin, amoxicillin, amoxycillin, ampicillin, augmentin, cloxacillin, piperacillin, flucloxacillin | None recorded | No |
| nsaid | ibuprofen, aspirin, diclofenac, naproxen, aceclofenac, ketorolac, mefenamic, etoricoxib, indomethacin, brufen, combiflam, ecosprin, voveran | None recorded | No |
| ibuprofen | ibuprofen, brufen, combiflam | None recorded | No |
| aspirin | aspirin, ecosprin | None recorded | No |
| sulfa | sulfamethoxazole, co-trimoxazole, cotrimoxazole, septran, bactrim, sulfasalazine | None recorded | No |
| cephalosporin | cefixime, cefuroxime, ceftriaxone, cephalexin, cefpodoxime, cefadroxil | None recorded | No |

This list is short and matters most. A brand not on it is missed. It is the first table to rebuild from an official
source (`docs/data-sources.md`).

## Thresholds

| Fact | Value | Where | Source | Reviewed |
|---|---|---|---|---|
| A short night | Under 6.5 hours | `mind-sleep`, the Daily Metrics heart-rate card, `labs-sleep` | None recorded | No |
| A full night | 7 hours or more | `mind-sleep`, `sleep-felt` | None recorded | No |
| An active day; a still day | 8,000+ steps (9,000 on the Daily Metrics card); under 5,000 | `mind-steps`, Daily Metrics | None recorded | No |
| Low steps with a desk job | Under 7,000 a day | `you-desk-steps` | None recorded | No |
| Resting heart rate that raises the smoking finding | Over 72 bpm | `you-smoking-heart` | None recorded | No |
| High blood pressure | 140/90 or above (14-day average) | `you-him-bp-`, Men's Health | None recorded | No |
| A raised waist (men) | 94 cm; 102 cm high | `you-him-waist-sugar`, Men's Health | None recorded | No |
| Overweight for the lab link | BMI 25 or more | `you-weight-labs` | None recorded | No |
| Underweight | BMI under 18.5 | My Fitness (no calorie gap) | None recorded | No |
| Low testosterone | Under 300 ng/dL; range 300 to 1,000 | `you-him-testosterone`, `MaleLabs` | None recorded | No |
| PSA upper line by age | 2.5 under 50, 3.5 in the 50s, 4.5 in the 60s, 6.5 after | `you-him-psa` | None recorded | No |
| Haemoglobin in pregnancy | 11 g/dL or more | `you-her-pregnancy-hb`, `FemaleLabs` | None recorded | No |
| Heavy periods worth an iron check | 3+ heavy days in 90 | `you-her-heavy-iron` | None recorded | No |
| A usual cycle | 21 to 35 days | Women's Health, `you-her-irregular` | None recorded | No |
| Ovulation | About 14 days before the next period | Women's Health, `you-her-cycle-heart` | None recorded | No |
| How often a condition's test is due | Every 3 to 6 months (diabetes, cholesterol, thyroid); "stale" after 6 months | `you-stale-` | None recorded | No |
| PHQ-9 and GAD-7: moderate | 10 or more; 15 or more weighs most | `mind-check-`, `mind-two-ways` | The questionnaires' published bands | No |
| Edinburgh check: high | 13 or more | `mind-check-` | Cox, Holden & Sagovsky, 1987 (named in the app) | No |
| PHQ-2: worth a talk | 3 or more | Men's Health mood check-in | None recorded | No |
| Men's signs check: high | 7 or more of 14 | `mind-men` | None recorded | No |
| Lowest daily calories | 1,200 (women), 1,500 (men) | My Fitness | None recorded | No |
| Extra calories when breastfeeding | 600 a day for 6 months, then 520 | My Fitness | ICMR-NIN 2020 (named in the code) | No |
| Protein with kidney disease | 0.8 g per kilo | My Fitness | None recorded | No |
| Sodium a day | 2,000 mg; 1,500 mg with high blood pressure | My Fitness | None recorded | No |

## Sex-specific lab ranges

`FemaleLabs` and `MaleLabs`. Elsewhere the app uses the range printed on the person's own report.

| Test | Women | Men | Source | Reviewed |
|---|---|---|---|---|
| Haemoglobin (g/dL) | 12 to 15.5 (11+ in pregnancy) | 13.5 to 17.5 | None recorded | No |
| Ferritin (ng/mL) | 15 to 150 | 30 to 400 | None recorded | No |
| Iron (µg/dL) | 50 to 170 | Not set | None recorded | No |
| HDL (mg/dL) | 50 or more | 40 or more | None recorded | No |
| Creatinine (mg/dL) | 0.5 to 1.1 | 0.7 to 1.3 | None recorded | No |
| TSH (mIU/L) | 0.4 to 4.0 (3.0 in pregnancy) | Not set | None recorded | No |
| Vitamin D (ng/mL) | 30 to 100 | Not set | None recorded | No |
| Vitamin B12 (pg/mL) | 200 to 900 | Not set | None recorded | No |

## Statements of cause in the app's own wording

These sentences state how the body works. A doctor should read each one.

| Sentence (shortened) | Where |
|---|---|
| "Protecting your sleep is one of the surest ways to protect your mood." | `mind-sleep` |
| "Carrying weight around the middle often goes with this, and losing even 5% of body weight tends to help both." | `you-weight-labs` |
| "Smoking raises heart rate and blood pressure. Within weeks of cutting down, resting heart rate usually drops." | `you-smoking-heart` |
| "Heavy periods are the most common cause of low iron in women." | `you-her-heavy-iron` |
| "Progesterone after ovulation nudges heart rate and temperature up." | `you-her-cycle-heart` |
| "Fat around the waist drives blood sugar up; losing even 5 cm helps both." | `you-him-waist-sugar` |
| "A raised PSA has many causes, most not cancer." | `you-him-psa` |
| "Alcohol lifts mood for an hour and lowers it for days after." | `mind-alcohol` |
| "In men, low mood often looks like this rather than sadness." | `mind-men` |
| "A device measures time asleep, not how rested you feel, so both can be true." | `sleep-felt` (new) |
| "Many results give no sign you can feel, so feeling fine doesn't settle it." | `lab-silent-` (new) |

## Not swept yet

This file was built by reading `CrossProfile.swift`, `ProfileReconcile.swift`, `HealthProfile.swift`, the lab tables in
`WomensHealth.swift` and `MensHealth.swift`, `UserProfile.allergy(for:)`, the mood bands in `Mind.swift` and the limits in
`Fitness.swift`. These hold medical content that still needs listing here line by line:

- The pregnancy guide, the screenings list and the cycle predictions (`Models/WomensHealth.swift`, `Views/WomensHealth/`)
- The built-in goals, checks and challenges and their wording (`Models/PersonalGoal.swift`, `PersonalChallenge.swift`, `CheckEngine.swift`)
- The plain-language notes on what each medicine does (Medicines)
- Workout plans and exercise guides (`Models/WorkoutPlan.swift`, `Design/ExerciseGuides.swift`)
- Diet plans and the food list (`Models/DietPlan.swift`, `FoodDatabase.swift`)
- The Care+ safety phrases (`shared/care-safety.json`), which are tested but not clinically reviewed
