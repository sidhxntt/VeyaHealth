# Outside sources and their licences

Updated 7 December 2026.

Every source of data or knowledge the app takes from outside, what it allows, what was taken and the credit it needs.
A source goes here before anything from it goes into the app.

## In use today

| Source | Used for | Licence or terms | Credit shown | Notes |
|---|---|---|---|---|
| USDA FoodData Central | Calories and nutrients in the food list | US government data | "Food data: USDA FoodData Central" on the Food screen | Indian dishes are estimated from standard recipes with USDA ingredients |
| Open Food Facts | Packaged foods by barcode | ODbL | "Packaged foods: Open Food Facts (ODbL)" on the Food screen | Implausible numbers are turned away (`OpenFoodFacts.implausible`) |
| ICMR-NIN 2020 | Extra calories when breastfeeding | Published dietary guidance | Named in the code only | Listed in `docs/medical-knowledge.md` |
| PHQ-9, GAD-7, Edinburgh Postnatal Depression Scale | The mood and anxiety check-ins | Published questionnaires; EPDS credited to Cox, Holden & Sagovsky, 1987 | On each check | Confirm the terms of each for use in an app before the App Store release |
| Apple Health (HealthKit) | Sleep, steps, resting heart rate; food and weight in My Fitness | Apple's HealthKit rules: never for advertising, never stored in iCloud | Named wherever its numbers show | `checklist.md` › Guidelines 5.1.1 and 5.1.3 |
| Anthropic API (Claude) | Care+ on the server, reading scanned documents, writing The Health Edit | Anthropic's commercial terms | Must be named in the Privacy Policy (not checked here) | `docs/care-plus.md` |
| The Health Edit's sources | Each story cites a page the model's web search returned, from a fixed list of sites (`magazine.DOMAINS`) | Each site's own terms; stories are written fresh, with the source named, dated and linked | Source name, date and link on every story, and a sources page | A story's picture is its source page's own preview picture, credited to the source |
| MakeHuman base mesh | The figures in the exercise demos | CC0 | None needed | `client/scripts/exercises/README.md` |

## Agreed on 7 December 2026, not yet used

These are for the medicine facts (questions 13, 14 and 19 in `docs/profile-questions.md`). Nothing from either is in the
app yet.

| Source | What it would give | Licence | Before using it |
|---|---|---|---|
| openFDA drug labels (`api.fda.gov/drug/label`) | A medicine's known side effects, interactions and warnings, by molecule, from its official US label | Public domain (CC0), per open.fda.gov/license | openFDA says not to rely on it for decisions about medical care, so every fact taken is still listed in `docs/medical-knowledge.md` for a doctor's review. US labels: check each molecule is the same medicine as sold in India |
| Common Drug Codes for India (C-DAC / NRCeS) | Indian brand names mapped to their generic medicine. The September 2025 release lists 86,498 branded medicines | **Not confirmed.** The terms are in a `License.txt` inside the download, which has not been read | Download the package and read `License.txt`. Use it only if it allows use inside a commercial app, and record the required credit here |

Rules for the medicine table when it is built:

1. Every row comes from an official label or the official brand list, never from memory.
2. Every row records its source and the date it was taken.
3. The app shows where a medicine fact comes from, next to the fact.
4. Wording stays "can" and "worth asking your doctor"; a label listing a side effect is not a finding that the medicine caused it.

## Looked at and not used

| Source | Why not |
|---|---|
| DrugBank | Any use or redistribution of its data needs a licence, paid for anyone who isn't an academic |
| Scraped lists of Indian medicines on GitHub | No clear origin or licence |

## Keeping this file true

- A new outside source is added here, with its licence, before it is used.
- When a source's data is refreshed, the date goes in its row.
- The credit shown in the app must match the credit this file says the source needs.
