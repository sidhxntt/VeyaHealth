# Disclaimers and hard rules

Updated 7 December 2026.

Every disclaimer the app shows: its exact wording, where it appears and what brings it up. Plus the rules that are never
broken, whatever a person asks. This is the single list to check new screens and new wording against, and to hand a
lawyer or App Store review. It has not been reviewed by a lawyer yet (`checklist.md`).

## Rules that are never broken

| Rule | Where it is enforced |
|---|---|
| **Never a diagnosis.** The app says what a record shows, what could be related and when to see a doctor. It never names a condition someone has. | Every Care+ prompt (`CareAdvisor`, the server's `care.SYSTEM`); every finding's wording (`docs/profile-rules.md`) |
| **Never a medicine to take.** No medicine, supplement, vitamin, herbal, ayurvedic or homeopathic remedy or other product, prescription or over the counter, and nothing the US FDA hasn't approved. | Every model prompt; `CareSafety.needsDoctorNote` and `suggestsAProduct` after the model; `magazine.suggests_taking`; cases in `shared/care-safety.json` |
| **Never start, stop or change a medicine or dose.** The app explains medicines already in a person's records and reminds them to take those. | The same prompts and checks; the wording of `tradeoff-`, `doses-lab-`, `rx-lab-` and `mind-rx-` findings |
| **Never a judgment on urgency beyond the fixed list.** Chest pain, trouble breathing, fainting, confusion, signs of stroke, severe bleeding, a high fever in a baby, thoughts of self-harm get "get medical help now". Nothing else is called urgent. | Care+ prompts; `CareSafety`; the `group-` finding states no urgency |
| **Self-harm never reaches a model.** A fixed, warm reply with regional help lines. | `CareSafety` on the phone, `care.py` on the server, `shared/care-safety.json` |
| **Never claims two records agree when they don't.** When records point different ways, or nothing explains how someone feels, the app says so and says it can't tell which is right. | `ProfileReconcile.swift`; Care+ prompts |
| **Sample numbers are never passed off as a person's own.** Labelled everywhere, never in the score, checks or doctor report. | `MetricsData`, `MetricsSourceBanner`, `usesSampleData` |
| **Under 18s are not accepted.** | Onboarding |
| **No calorie gap** under 18, at a BMI under 18.5, in pregnancy or postpartum, or with a history of disordered eating. | `Models/Fitness.swift` |

## Disclaimers shown, word for word

| Where | Wording | When |
|---|---|---|
| Intro, before getting started | "Veya Health doesn't diagnose. By getting started you agree to our " (then the Terms and Privacy links) | Always |
| Onboarding | "Veya Health doesn't diagnose or replace your doctor. In an emergency, call your local emergency number." | Always |
| Profile, footer | "Veya Health gives general information, not medical advice." | Always |
| Legal, Medical Disclaimer, lead | "Veya Health and Care+ help you keep track. They don't replace your doctor." | Always |
| Legal, Medical Disclaimer, **Not a doctor** | "Care+ answers, health scores, connections, trends, suggested goals and the health magazine are general information based on your records. They can be wrong or incomplete." | Always |
| Legal, Medical Disclaimer, **Your health score** (new) | "The score counts how your own records connect. It isn't a diagnosis or a measure of how healthy you are, and a high score doesn't mean nothing needs attention. It's built only from what you've added, so it can't see what isn't in your records." | Always |
| Legal, Medical Disclaimer, **When records disagree** (new) | "When two of your records point different ways, or nothing in them explains how you feel, Veya Health says so. It can't tell which is right. That's a question for your doctor." | Always |
| Legal, Medical Disclaimer, **Medicines** | "Veya Health never suggests a medicine, supplement or remedy to take. Never start, stop or change a medicine or dose because of something in Veya Health. Ask your doctor or pharmacist." | Always |
| Legal, Medical Disclaimer, **Exercise** | "Workout plans are general. Check with your doctor before starting a new exercise plan, especially with a health condition, and stop if anything hurts or you feel unwell." | Always |
| Legal, Medical Disclaimer, **Food and calories** | "Calories and nutrients are estimates, from USDA data, standard recipes, product labels or photos. Targets are general. If you have a condition such as diabetes, kidney disease or an eating disorder, agree your targets with your doctor or dietitian." | Always |
| Legal, Medical Disclaimer, **Emergencies** | "If you have chest pain, trouble breathing, fainting, confusion or any other urgent symptom, call your local emergency number right away." | Always |
| Legal, Medical Disclaimer, **Sample data** | "Until you connect Apple Health, Daily Metrics shows sample numbers for sleep, steps and heart rate. They're labelled as samples everywhere they appear, aren't yours, and never count towards your score, checks or doctor reports." | Always |
| Legal, Terms, **Not medical care** | "Veya Health, its insights and Care+ give general information. They are not a diagnosis, treatment or medical advice. See the Medical Disclaimer." | Always |
| Health Profile, "How your score is built" | "Your score comes from connections: places where two of your records, or your records and your profile, say something about each other. A result out of range counts too, even when nothing else mentions it. It isn't a diagnosis or a measure of how healthy you are." | Opening the score |
| Health Profile, score held | "Your score can't read Excellent while one finding needs a look. The things going well don't cancel it out." or "Your score is held at Fair or below until this is sorted: <finding>." | The guard lowers the score |
| Health Profile, mixed findings | "<n> things are helping and <n> need watching. The score balances them out, so look at the ones to watch on their own." | Both kinds present |
| A connection asked about in Care+ | "This is a pattern in your records worth raising with your doctor, not a diagnosis. Keep logging so the picture gets clearer." | Care+ opened from a connection |
| Daily Metrics | "Sample numbers, not yours" | Before Apple Health is connected |
| PHQ-9, GAD-7, Edinburgh checks | "... used by doctors worldwide. A score, not a diagnosis." | On each check |
| Workout plan | "Not medical advice. Check with your doctor before starting a new exercise plan, and stop if anything hurts or you feel unwell." | Always |
| Workout setup | "Not medical advice. Check with your doctor before starting a new exercise plan, especially with a health condition." | Always |
| Food | "Food data: USDA FoodData Central. Indian dishes are estimated from standard recipes with USDA ingredients, so homemade portions can differ. Packaged foods: Open Food Facts (ODbL). General information, not medical advice." | Always |
| The Health Edit, last page | "General health information, not medical advice. Talk to your doctor about what's right for you." | Always |
| Health Card QR | "Scan for this card as text. General information, not medical advice." | Always |
| Doctor report, footer | "<name> · made with Veya Health on <date>. General information, not a diagnosis." | Every page |
| Fertile window | Always says it isn't contraception (wording in `WomensHealthView`) | Whenever the window shows |

## Wording every finding follows

The findings in `docs/profile-rules.md` are written to these rules. New findings must be too.

- **"Can", "might", "could", "worth asking".** Never "is causing", "means you have" or "you should take".
- **Name the records.** Say which result, which nights, how many notes and on what dates, so the person can check.
- **Say when the app can't tell.** "Your records can't tell which", "nothing in your records explains", "both can be true".
- **Send medicine questions to the doctor or pharmacist.** A finding about a medicine ends with telling the doctor, and never with stopping or changing it.
- **How the person feels counts.** A device reading never overrules what someone wrote about their own night or mood.
- **No urgency.** A finding says "show your doctor" or "take these to the same appointment". Only the fixed list says "now".

## Not yet in place

| Missing | Why it matters |
|---|---|
| A line on each finding's card saying where a medical fact comes from | Planned with the medicine facts from official labels (`docs/data-sources.md`) |
| A doctor's review of the medical facts in `docs/medical-knowledge.md` | The facts are worded carefully but unreviewed |
| A lawyer's review of this list, the Terms and the Privacy Policy (DPDP Act, Anthropic, sync and encryption) | Open in `checklist.md` |
| The website's "Updated" date is one date for all three legal pages (17 November 2026); the Medical Disclaimer changed on 7 December 2026 | `web/components/LegalPage.tsx` needs a date per page |
