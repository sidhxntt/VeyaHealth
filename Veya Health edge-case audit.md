# Veya Health: edge-case audit

Dec 5, 2026 · @Sid

## Summary

This covers the iPhone app, the backend, sync between them and the website. Every row comes from reading the code as it stood on 5 December 2026. Nothing was run on a phone or against a live server.

How to read the status column:

- **Handled**: the code deals with it.
- **Partly**: some of it is dealt with, and the row says which part is not.
- **Not handled**: the code shows the gap.
- **Not checked**: I did not confirm it either way.

### Fix these first

Ordered by how much harm each can do to a real person.

1. **Medicine reminders run out.** Only the next 44 are scheduled, and they are topped up only from the Medicines screen. A person on three medicines who does not visit that screen stops getting reminders in under five days. Reminders also stay silent while the app is open and still fire after an early dose.
2. **Care+ on the phone has no crisis screening.** On phones with Apple Intelligence, a message about self-harm goes to the on-phone model with no fixed reply and no help lines. The server path screens in English only.
3. **Travel can make today's dose look untaken.** Days are stored as local midnight, so a time-zone change shifts logs by a day. The same flaw breaks streaks and food days.
4. **The app cannot open offline.** A signed-in person with no connection is held at the sign-in screen and cannot see their own records.
5. **Ordinary network trouble signs people out, and sign-out can lose data.** A failed token refresh erases the session. Signing out clears the phone even when the last push failed.
6. **Sync can pick the wrong winner, and one path can delete everything.** Changes are stamped when pushed, not when made, so stale offline edits win. Deletions are inferred from records being absent locally, so a database read error could wipe the account on every device.
7. **Date of birth before 1970 is thrown away.** Everyone over about 56 loses their age, and with it resting burn and age-based screenings.
8. **Sleep, steps and heart rate are sample numbers.** They feed the Health Profile, the score, Care+ and a heart-rate alert.
9. **Scanned documents lose data.** A scan can stick on "Reading…" for good, phones with Apple Intelligence get no lab values, only page one of a report is used, and an old report counts as today's.
10. **Uploads have no limit on cost.** Every page is read by the model on the server, retries create duplicates, and nothing caps it.
11. **Three built pieces are not connected.** The force-update screen, the Care+ on/off switch and Apple/Google account linking exist in code but no screen or launch step uses them.
12. **No age check, and the website's download button points to a placeholder.**

### What already holds up

- The server refuses to start in production with a default secret, missing encryption keys or no model key.
- Stolen refresh tokens are detected and the session is cancelled, and account deletion revokes Sign in with Apple first.
- Calorie targets have a floor, a capped deficit and no deficit in pregnancy.
- Cycle predictions cope with no history, irregular cycles and late periods.
- Sensitive notifications never say what they are about.
- Sync pages large pushes and pulls, repeats safely after a crash, and loads parent records before their logs.
- The intro and the website both respect Reduce Motion.

The sections below list every case, area by area. [What I did not check](#what-i-did-not-check) says where this audit stops.

## Sign-in, sessions and account

The biggest gap in this area is that the app needs the server to open at all, and several ordinary network hiccups end in a silent sign-out.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Opening the app with no internet, already signed in | Launch waits for a successful pull from the server. Without one the person stays on the sign-in screen with a "Couldn't sign you in" toast and cannot see anything stored on the phone. | Not handled |
| Server down or slow at launch | Same as offline. The message shown is "Can't reach the server. Is the backend running? (make up)", which is developer wording. | Not handled |
| Network drops during a token refresh | Any failure of the refresh call, including a timeout or a server error, erases the saved session and signs the person out. | Not handled |
| Two requests hit an expired token together | Both refresh with the same token. The server reads the second as a stolen token and cancels the whole session. The same happens when a refresh reply is lost on the way back. | Not handled |
| Session ends while the app is open (account deleted or merged elsewhere, token revoked) | The saved session is erased but the screen stays open. Edits keep failing with "Some changes weren't saved" until the next launch. | Not handled |
| Signing out with unsynced changes and no internet | One push is tried, then the phone is cleared whatever the result. Unsynced changes are lost with no warning. | Not handled |
| Signing out offline | The server never hears about it, so the session (60 days) and the push token stay registered. | Not handled |
| Reminders after sign-out | Medicine, cycle and men's health notifications already scheduled keep firing on the signed-out phone, naming the medicine. | Not handled |
| Access token after sign-out | Still valid for up to 15 minutes. | Partly |
| Same person uses Apple one day and Google another | Two separate accounts, and the second looks empty. The server can link and merge, and the app has the calls, but no screen uses them yet. | Not handled |
| Merging two accounts (server) | Records move across. The merged-away account's profile and settings are dropped, and a phone still signed in to it is signed out and loses unsynced changes. | Partly |
| Not opening the app for 60 days | The session expires and the person signs in again. Data on the phone is kept and pushed if they return to the same account. | Handled |
| A different person signs in on the same phone | The first person's data is cleared from the phone before the new account loads. | Handled |
| Closing the Apple or Google sheet | Nothing happens, no error shown. | Handled |
| Apple sign-in sent without a nonce | The server skips the nonce check when none is sent. The app always sends one. | Partly |
| Many sign-in attempts | 30 per 15 minutes per client address. Behind a proxy all users may share one address. | Not checked |
| Google sign-in for people outside the test list | Blocked until the consent screen is published. | Not handled |
| Apple Account access removed in iOS Settings | The app does not listen for this, so the session carries on until it expires. | Not checked |
| Deleting the account | Apple sign-in is revoked first (a failure is logged and does not block), then rows, then files. A failed file delete leaves an encrypted orphan file. | Partly |
| Deleting the account while offline | The request fails and nothing is cleared. | Handled |
| Deleting the account with Apple Health sharing on | Food and weigh-ins already written to Apple Health stay there. | Not handled |
| Deleting and reinstalling the app | The session lives in the Keychain, so a reinstall opens straight into the account without the intro. | Not handled |
| App version too old for the server | The server has a minimum-version setting and the app has an "Update Veya Health" screen, but nothing loads the setting or shows the screen. | Not handled |
| People under 18 | No age check at sign-up, and no parental consent step. India's DPDP Act asks for one for health data. | Not handled |
| App lock on a phone with no passcode | The lock opens without any check. | Partly |
| App lock and the app switcher preview | The lock is drawn as a blur over the content when the app goes to the background. Whether the preview hides records in time needs a device test. | Not checked |
| Demo sign-in route | Debug builds only, and the server route does not exist in production. | Handled |

## Sync and offline

Sync works for one phone with a steady connection. The gaps appear with two devices, long offline spells, travel, and anything that makes the local database look emptier than it is.

| Edge case | What happens today | Status |
| --- | --- | --- |
| An old offline edit syncs after a newer edit from another device | Every change is stamped with the time it is pushed, not the time it was made. The older edit wins because it arrived last. | Not handled |
| A phone whose clock is set ahead | The server trusts the phone's time with no limit, so that phone's version wins every conflict until real time catches up. | Not handled |
| The same record edited on two devices | The whole record from the later push replaces the other. There is no field-by-field merge. | Not handled |
| Profile edited on two devices | The profile is one record (name, date of birth, height, weight, conditions). Changing weight on one phone and conditions on the other loses one of the two. Settings behave the same way. | Not handled |
| The losing device | Takes the server's copy and shows "Updated from your other device". | Handled |
| Deleted on one device, edited on the other | Whichever push arrives later wins, so a deleted record can come back or an edit can vanish. | Partly |
| Local database unreadable or empty while the sync file survives | Deletions are detected by absence: anything synced before that is missing locally is deleted on the server. A failed read returns an empty list, so a database error could delete the account's records on every device. | Not handled |
| Restoring the phone from an old backup | Old records are pushed with fresh timestamps and overwrite newer data on the server. | Not handled |
| One record the server refuses (over 256 KB, or a kind it does not know) | The whole batch of up to 500 fails, on every save, with the same toast each time. Nothing after it syncs. | Not handled |
| Newer app, older server | A new record kind is refused and blocks the batch, as above. | Not handled |
| Older app, newer data | Unknown kinds are skipped and the cursor moves on. After the app updates, those records do not arrive on that phone until it signs out and in. | Not handled |
| Older app pushes settings | Settings keys it does not know are missing from its push, and the newer phone then removes them. | Not handled |
| Two pushes land on the server at the same moment | Pull uses one global counter. A row that commits late with a lower number can be skipped by a device that already pulled past it. | Not handled |
| Changes from another device while the app is open | Pull runs at launch and when the app comes back to the front. There is no background sync, so changes appear on reopening. | Partly |
| An edit made during a pull | The server's echo of the earlier version can overwrite it. The window is short. | Not handled |
| The same thing logged on two phones offline (a dose, a weigh-in) | Both are kept as separate records, so it is counted twice. | Not handled |
| Travelling across time zones, or a second device in another zone | Days are stored as local midnight. In a new zone, logs shift by a day: a dose taken today can show as not taken, and streaks can break. | Not handled |
| Daylight-saving days | Times are counted as minutes after midnight, so they land an hour off on the two change days. Not an issue in India. | Not handled |
| The person changes the phone's date | Streaks, doses and "today" follow the phone's date. | Not handled |
| More than 500 changes, or more than 1,000 to pull | Sent and fetched in pages. | Handled |
| App closed mid-push | The same changes are sent again next time and the server accepts repeats. | Handled |
| App sent to the background mid-edit | One push is started. It has no background time request, so iOS may cut it off. It goes with the next launch. | Partly |
| Child records arriving before their parent | Pulled changes are sorted so medicines, goals and challenges load before their logs. | Handled |
| Log whose parent was deleted on another device | Kept as an orphan with no parent. | Partly |
| Years of history | Every save re-hashes every record on the main thread, and any settings write triggers it. Deleted records are kept on the server forever. Both grow without limit. | Not handled |
| Phone storage full | Saves to the database and the sync file fail silently. | Not handled |
| App update that changes the data model | There is no migration plan. A change iOS cannot migrate by itself would crash at launch. | Not handled |
| "Delete everything" while keeping the account | Clears the phone, and sync then deletes the same records on every device. There is no undo. | Partly |

## Backend API and operations

The server refuses to start in production with unsafe settings, and the admin and metrics routes are locked down. The gaps are cost controls on uploads and what happens when Redis or the worker is down.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Production started with the default secret or no encryption keys | The server refuses to start. | Handled |
| Production started without the Anthropic key | The server refuses to start. In development it answers with a labelled offline stand-in. | Handled |
| Encryption keys lost | Every record and document becomes unreadable. Nothing in the code can recover them, so the keys need their own backup. | Not handled |
| Redis down | The rate limiter lets everything through, and document jobs cannot be queued. | Not handled |
| Worker down or crashed | Uploaded documents stay "processing" with nothing to pick them up later. | Not handled |
| Database down | Requests fail with a 500 and the app shows a toast. The readiness check reports it. | Partly |
| Flood of sync pushes or pulls from one account | No rate limit on either, and no cap on request size in the app itself. | Not handled |
| Flood of uploads from one account | No rate limit, and each upload starts a model reading. | Not handled |
| Care+ daily cap (200,000 tokens) | Enforced for Care+ questions. Document reading adds to the count but is never blocked by it. | Partly |
| Care+ cap near the limit with several requests at once | The check and the count are separate steps, so parallel requests can overshoot. | Partly |
| "Daily" for people outside India | The day rolls over on India time for everyone. | Partly |
| A write retried after a lost reply | The server supports idempotency keys. The app sends one only when registering the push token. Sync pushes are safe to repeat anyway. Uploads are not. | Partly |
| Server crash in the middle of a keyed request | The key stays marked as in progress, and retries get "still being saved" for 24 hours. | Partly |
| Push token when the phone changes account | The token moves to the last account that signed in. | Handled |
| Dead push tokens | Removed when Apple reports them. | Handled |
| Push sent with an unexpected environment value | Would raise an error in the worker. | Not handled |
| Notification types switched off in settings | The server reads the synced setting and does not send. | Handled |
| APNs not configured | Pushes are logged only. | Handled |
| Admin routes | Need a token, are rate limited and logged, and do not exist without the token set. They show counts only. | Handled |
| Metrics route in production | Needs its token, or does not exist. | Handled |
| Document files kept on the server's local disk | Lost on a redeploy to a fresh machine, and not shared between machines. Object storage is still on the to-do list. | Not handled |
| Backups, error tracking, uptime alerts | Not set up yet (listed in TODO.md). | Not handled |
| App served over plain http | The app's default address is http://localhost:8000 when no production address is configured. | Not handled |
| Care+ usage when two accounts merge | The kept account's count stays. The merged-away account's count for the day is dropped, a small leak in the cap. | Not handled |

## Documents: lab reports and prescriptions

Reading happens on the phone first and on the server second. Most of the gaps come from the two paths not agreeing, and from each page being treated as its own document on the server.

| Edge case | What happens today | Status |
| --- | --- | --- |
| App closed or crashes while a scan says "Reading…" | Nothing restarts the reading at the next launch. The document stays on "Reading…" for good and is never uploaded. | Not handled |
| Phone with Apple Intelligence | The on-phone model writes only a title, a category and a summary. Lab values and the medicine list are filled only by the server path, so these phones get no values for trends or the Health Profile. | Not handled |
| Phone without Apple Intelligence | Pages go to the server and the app waits up to 60 seconds for page one. | Handled |
| Server reading takes longer than 60 seconds | The app gives up and keeps a bare title. The result that arrives later is never fetched, even though a "ready" push can be sent. | Not handled |
| Report with several pages | Each page is uploaded and read as a separate document, and only page one's result is used. Values on later pages are lost. | Not handled |
| Blurry photo, or no text found | The document is saved with an empty title and no message that it could not be read. | Partly |
| An old report scanned today | Trends and period reports use the scan date. There is no report-date field, so a result from last year counts as today's. | Not handled |
| The same report scanned twice | Both are kept and both count in trends. | Not handled |
| A family member's report | Nothing marks whose report it is, so it merges into the person's own profile. | Not handled |
| A photo that is not a medical document | Not confirmed either way. | Not checked |
| Upload retried after a lost reply | The server has no uniqueness on the page id and the app sends no idempotency key, so a duplicate is stored and read again. | Not handled |
| Reading cost | Every page of every document is uploaded and read by the model on the server, even when the phone already read it. No rate limit and no cap. | Not handled |
| Queue or worker failure after upload | The row stays "processing" with nothing to retry it. | Not handled |
| Retry pressed while still processing | A second job is queued for the same document. | Not handled |
| File saved but the database write fails | An orphan encrypted file is left in storage. | Not handled |
| Document deleted while being read | On the phone the reading task then writes to a deleted record, which can crash. On the server not confirmed. | Not checked |
| Document deleted while offline | The server copy is removed at the next successful sync. | Handled |
| File over 15 MB | Refused by the server. The phone shrinks pages to 2,000 px JPEGs, well under the limit. | Handled |
| Wrong file type | The server trusts the type the client declares. | Partly |
| PDFs (server) | Over 10 pages is cut off without notice, and text over 24,000 characters is cut. Locked or damaged files get "Couldn't read this document". A PDF with a thin text layer and scanned results skips OCR. | Partly |
| Hindi, regional-language or handwritten prescriptions | Server OCR is English only. | Not handled |
| Dates on reports | Read as day/month. Right for India, wrong for US-style dates. | Partly |
| Test names matched loosely | A fuzzy match can file a value under the wrong test. | Not handled |
| Units that differ between labs, values like "<0.01", ranges by age or sex | Not confirmed in this pass. | Not checked |
| A wrongly read value | Whether the person can correct it by hand was not confirmed. | Not checked |
| New phone | Pages download from the server. If one page is missing, none of that document's images are saved. | Partly |
| "Ready" push | Sent once per document (page one) and never says what is in it. | Handled |
| Camera permission refused | Not confirmed. | Not checked |
| Storage full when saving pages | Not confirmed. | Not checked |

## Care+

Care+ answers on the phone when Apple's model is available and on the server otherwise. The safety screening exists only on the server path.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Someone writes about suicide or self-harm on a phone with Apple Intelligence | The question goes to the on-phone model. No crisis screening runs there and no help lines are shown. The prompt only tells the model to mention urgent physical symptoms. | Not handled |
| The same message on the server path | An English pattern check (plus three Hinglish phrases) returns a fixed crisis reply. | Partly |
| Crisis wording in Hindi or another language, with typos, or paraphrased | Missed by the pattern check. | Not handled |
| Crisis wording earlier in the conversation | Only the current question is screened. | Not handled |
| A factual question that contains a trigger word ("what counts as an overdose of paracetamol") | Gets the fixed crisis reply. | Partly |
| Help lines for the right country | The server picks by a region the client sends, India by default. The app does not show the server's help-line list yet. | Partly |
| Insight takes, idea lists and meal photos | Not screened. Lower risk because they do not carry free text from a person in distress. | Partly |
| Follow-up questions ("what about the second one?") | The conversation so far is not sent, so each question is answered without the earlier turns. | Not handled |
| Long Health Profile | Cut at 12,000 characters from the end, with no sign that anything was left out. | Not handled |
| Sleep, steps and heart rate in the profile | These are sample numbers until Apple Health is connected, and Care+ can quote them as the person's own. | Not handled |
| Two records that disagree (a good lab result and poor sleep) | Since 7 Dec: a rule works the conflict out (`labs-sleep`), the Health Profile shows it, and Care+ is given the same finding and told to explain it (`docs/profile-rules.md`, `docs/care-plus.md`). | Handled |
| Advice that suggests a new medicine or a dose change | The prompts forbid it. Nothing checks the answer afterwards. | Partly |
| Text inside a scanned document or a note that tries to instruct the model | Document text flows into the profile unfiltered. Not tested. | Not checked |
| Too many questions (20 a minute, or the daily cap) | The server answers with a clear message. The app drops it and shows "Care+ couldn't answer just now". | Partly |
| Slow answer | No streaming, and requests time out at 30 seconds with the same generic line. | Partly |
| Model refuses | A fixed line: "I can't help with that one". | Handled |
| No connection and no on-phone model | A clear "unavailable" message. | Handled |
| Care+ switched off on the server | The app has "paused" wording, but it never loads the server's switch, so it always believes Care+ is on. | Not handled |
| Meal photo with no food, or a mixed plate | "No food found", or the server's estimate with a note to check portions. | Handled |
| Follow-up reminder with notifications refused | The app checks permission before offering it. | Handled |
| Hold-to-speak with microphone or speech permission refused | Not confirmed. | Not checked |
| Saved takes after the records change | Whether a cached take is refreshed was not confirmed. | Not checked |

## Health Profile, Daily Metrics and checks

Two things here affect every person: the body numbers are not yet the person's own, and one date bug hides the date of birth for older people.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Sleep, steps and resting heart rate | Sample numbers until Apple Health is connected (the open `healthkit` to-do). They feed the Health Profile, the score and the stories. | Not handled |
| "High resting heart rate" check | Reads the same sample numbers, so an alert can fire on data that is not the person's. | Not handled |
| Born before 1 January 1970 | The date of birth is stored as seconds since 1970 and anything at or below zero is treated as "not set". Everyone older than about 56 loses their age: no resting burn, no age-based screenings, an incomplete profile. | Not handled |
| Signals that disagree | Since 7 Dec: findings are read against each other (`Models/ProfileReconcile.swift`), and good findings can't cancel one that needs a look (`ScoreGuard`). What is still open is in `docs/profile-questions.md`. | Partly |
| Checks while the app is closed | Checks run only when the app opens or comes back to the front, so an alert waits until then. | Not handled |
| The same check on two phones | The list of fired checks is kept per phone, so both alert. | Not handled |
| Days when the app was not opened | The score history fills in the missing days at the next open. | Handled |
| Score history from two phones | Whether both phones save a snapshot for the same day was not confirmed. | Not checked |
| Lab trend across reports | Ordered by scan date, not report date (see Documents). | Not handled |
| Lab values in different units between reports | Not confirmed. | Not checked |
| Reference ranges in pregnancy | Separate ranges exist for women's health and pregnancy. | Handled |
| New account with no records | Empty states were not looked at screen by screen. | Not checked |
| Height and weight entry | Centimetres and kilograms only. The allowed ranges were not confirmed. | Not checked |
| BMI for teenagers, athletes or in pregnancy | Not confirmed. | Not checked |
| Health Card and doctor report with long names or many medicines | Layout overflow was not tested. | Not checked |

## Medicines and reminders

Reminders are local notifications that the app schedules ahead of time. The main risk is that they quietly run out.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Person does not open the Medicines screen for a while | Only the next 44 reminders within 14 days are scheduled, and they are refreshed only when the Medicines screen opens, a medicine is saved, or notification settings change. Opening the app is not enough. Three medicines three times a day run out in under five days. | Not handled |
| New phone, reinstall, or a medicine added on another device | The medicine syncs in, but no reminder exists on this phone until the Medicines screen is opened. | Not handled |
| Dose logged before its reminder | The reminder still fires. | Not handled |
| Reminder time arrives while the app is open | Local notifications are not shown in the foreground, so nothing appears. | Not handled |
| Two devices | Each schedules its own reminders. Taking the dose on one does not silence the other. | Not handled |
| Notifications refused, or a Focus mode is on | Reminders do not arrive. They are not marked time-sensitive. Whether the app warns that permission is off was not confirmed. | Not checked |
| iOS limit of 64 pending notifications | The app keeps to 44 for medicines to leave room for the rest. | Handled |
| Taking or skipping from the notification | No actions on the notification. The person has to open the app. | Not handled |
| Dose time edited after doses were logged | Logs are matched by the old time, so today's taken dose shows as not taken. | Not handled |
| Travelling to another time zone | Reminders follow the new local clock. Logs are stored by local day, so today's dose can show as not taken, which invites a double dose. | Not handled |
| Daylight-saving change days | Reminders land an hour off. Not an issue in India. | Not handled |
| Same dose logged on two phones offline | Two logs are kept. | Not handled |
| Schedules the app cannot express | Every N hours, four or more times a day, monthly, tapering doses, on-and-off cycles. Weekly works through "specific days". | Not handled |
| Strengths such as 2.5 mg, 12.5 mcg or 81 mg | The amount picker for mg runs 5 to 2,000 in steps of 25. Whether odd strengths can be typed was not confirmed. | Not checked |
| "Only when needed" medicines | Counted per day with no daily maximum. | Not handled |
| Course with a set number of days | Stops being due after the last day. | Handled |
| Late doses | A check can flag doses over a set time late, when the app is opened. | Partly |
| Medicine the person is allergic to, duplicates, interactions | Names are free text and nothing is compared with the allergies in the profile. | Not handled |
| Deleting a medicine | Its dose history is deleted with it. | Partly |
| Medicines pre-filled from a scanned prescription | A wrongly read name or dose was not tested. | Not checked |

## My Fitness

The calorie maths has sensible guard rails. The gaps are the people it should not be giving a deficit to, and Apple Health failing quietly.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Aggressive weight-loss pace | The deficit is capped at 25% of daily burn, and the target never goes below 1,200 kcal (1,500 for men) or the resting burn. | Handled |
| Pregnant or postpartum | No deficit is applied. Extra needs for breastfeeding are not added. | Partly |
| Height, weight or date of birth missing | A typical-day figure is used and the screen says what is missing. | Handled |
| Person sets their own calorie target | It replaces the calculated one and skips the floors. The lowest value the picker allows was not confirmed. | Not checked |
| Under 18, underweight with a loss goal, or a history of disordered eating | No rule for any of these was seen in the targets. | Not handled |
| Diabetes on insulin, kidney disease (protein) | Only high blood pressure changes a target (sodium). | Not handled |
| Goal weight below a healthy range | Not confirmed. | Not checked |
| Barcode not in Open Food Facts, no energy value, or under 8 digits | Returns nothing. The wording shown was not confirmed. | Partly |
| Barcode data wrong or per serving instead of per 100 g | Crowd-sourced data is trusted as it comes. | Not handled |
| Label in kilojoules only | Converted to kcal. | Handled |
| Barcode lookup offline or slow | Gives up after 12 seconds and returns nothing. | Partly |
| Meal photo: mixed plate, unknown dish, server unreachable | Falls back from phone to server, then to a clear message asking to search instead. Portions are labelled as estimates. | Handled |
| Recipe with zero servings or zero pot weight | Guarded, treated as one. | Handled |
| Apple Health permission refused | iOS does not report a refusal as an error, so the switch shows on while nothing is saved or read. | Not handled |
| Saving to Apple Health fails | Ignored without a message. | Not handled |
| Apple Health switched off, then a food entry deleted | The copy in Apple Health is left behind. | Not handled |
| Two other apps log the same meal | "From other apps" adds both. | Not handled |
| Weigh-ins from a scale | Read for the last 90 days. A manual entry and a scale entry on the same day were not tested. | Not checked |
| Gaps between weigh-ins | The smoothed trend accounts for the gap. | Handled |
| Food logged near midnight, or after travel | Stored by local day (see Sync). | Not handled |
| Diet plan with many exclusions | Parts with no allowed food are skipped, so a meal can come out thin. Portions scale between 0.3 and 3 times. | Partly |
| Medical diets (diabetic, renal, coeliac) | Not confirmed. | Not checked |
| Absurd entries (weight of 500 kg, 10,000 g of a food) | Input limits were not checked. | Not checked |

## Goals, challenges, workouts, Mind, Women's and Men's Health, water

I read the models behind these, not every screen, so this section has the most "not checked" rows.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Missing a day in a challenge | Slack comes from a shortened goal and bonus days, and Protect can restore recent missed days. Past that the challenge fails. | Handled |
| Challenge streak after travel or a clock change | Days follow the local calendar, so a streak can break or double (see Sync). | Not handled |
| Logging a challenge for a past or future day | Not confirmed. | Not checked |
| Challenge reminder after the challenge ends or fails | Not confirmed. | Not checked |
| Quit challenges (alcohol, smoking) | Stopping alcohol suddenly can be medically risky for heavy drinkers. No warning was looked for. | Not checked |
| Workout plan with an injury, a condition or pregnancy | The plan reads current prescriptions. Other limits were not confirmed. | Not checked |
| Workout interrupted by a call or the app closing | Not confirmed. | Not checked |
| Low mood for several days | A check can flag a low run. Crisis lines listed in Mind are Indian (Tele-MANAS 14416). What people elsewhere see was not confirmed. | Partly |
| Calm sounds with music playing or the silent switch on | Not confirmed. | Not checked |
| No cycle history yet | Assumes a 28-day cycle and a 5-day period. | Handled |
| Irregular cycles | Averages the last six, ignores gaps under 15 or over 60 days, and flags cycles outside 21 to 35 days or varying by more than a week. | Handled |
| A month not logged | Two cycles read as one long cycle and get flagged as irregular. | Partly |
| Late period | Predictions stop, and after 7 days it is flagged as late. | Handled |
| Hormonal contraception, PCOS, perimenopause | Predictions and the fertile window are still calculated from averages. | Not handled |
| Fertile window used to avoid pregnancy | Whether the screen says it is not contraception was not confirmed. | Not checked |
| Pregnancy past the due date, or a pregnancy that ends early | Progress stops showing about three weeks past the due date. A gentle way out after a loss was not looked for. | Not checked |
| Period and screening reminders on a shared phone | Wording is discreet and never says what it is about. | Handled |
| Age-based screenings (women and men) | Need the age, so the pre-1970 date-of-birth bug hides them from the people most likely to need them. | Not handled |
| Trans and non-binary people | Features follow sex at birth, with a switch to turn Women's or Men's Health on or off. | Partly |
| Water logging with very large amounts | No upper limit was looked for. | Not checked |

## Intro, onboarding, navigation, accessibility and devices

Most of these depend on how screens behave on a real phone, which I could not run. Rows marked "handled" are from the code.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Intro with VoiceOver, Switch Control or Reduce Motion on | Auto-slide is off for all three. | Handled |
| Intro while a finger is down or a swipe is under way | Auto-slide waits. | Handled |
| Intro photos missing from the build | A gradient is shown in their place. The photos still need `./scripts/intro-art.sh` run once. | Handled |
| "Get started" swiper let go early, or the touch cancelled by a call | Springs back. | Handled |
| "Get started" swiper with VoiceOver | Whether it can be activated without dragging was not confirmed. | Not checked |
| Intro sound over the person's music or with the silent switch on | Not confirmed. | Not checked |
| Saved session at launch | "Opening your account…" shows in place of the buttons, and the buttons come back if it fails. | Handled |
| Onboarding left half way | Leaving signs the person out. The "done" flag syncs, so a second phone skips onboarding. What is kept from a half-finished run was not confirmed. | Partly |
| No name entered | Greets with "there". | Handled |
| Very long names, emoji, right-to-left text | Not tested. | Not checked |
| Larger text sizes (Dynamic Type) | The typography builds fonts at fixed sizes. Whether they scale with the system setting was not confirmed and is likely not. | Not checked |
| Dark mode | The app forces light mode. | Handled |
| iPad | iPhone only, so it runs in the scaled iPhone window. | Handled |
| Small phones | The intro scales from a 393 by 852 layout with a compact mode. Other screens were not checked on a small phone. | Not checked |
| Languages other than English | English only. | Not handled |
| Tapping a push while signed out or locked | The destination is kept and opened after sign-in. Only the documents screen is supported. | Handled |
| A record deleted by sync while its screen is open | The lookup returns nothing and the screen goes blank. Screens holding the record directly were not tested. | Not checked |
| App closed in the middle of adding something | Whether a half-filled form survives was not confirmed. | Not checked |
| Notification permission refused | Asked in several places. Whether any screen says reminders are off was not confirmed. | Not checked |
| White flash at launch | Still there in the simulator (open item in checklist.md). | Not handled |
| Health Card image or doctor report shared | Leaves the app through the share sheet with health data in it, as intended. | Handled |
| Screenshots and screen recording | Not blocked. | Not handled |

## Website

The site is a static export, so there is no server to fail. The gaps are the download link and a few claims.

| Edge case | What happens today | Status |
| --- | --- | --- |
| Tapping the main download button | Opens `https://apps.apple.com/app/idYOUR_APP_ID`, a placeholder that leads nowhere. | Not handled |
| Android or desktop visitor | Gets the same App Store link. | Not handled |
| Opened inside Instagram, WhatsApp or another in-app browser | The button opens a new window, which some in-app browsers block. | Not checked |
| Reduce Motion | Every animated component checks the setting. | Handled |
| JavaScript off | Text is in the exported HTML. Interactive sections do not move. | Partly |
| Sound | Off until the visitor turns it on. | Handled |
| Mind photo missing | An amber gradient shows. The photo file is not in the repo yet, so the gradient is what visitors see today. | Partly |
| "Talk to someone · 14416" | An Indian number. It does nothing on a desktop and is wrong for visitors outside India. | Partly |
| Older browsers | The page relies on container-query units and CSS zoom. Not tested on old Safari or Firefox. | Not checked |
| Screen widths | Checked at 1440 and 390 px only. | Partly |
| Wrong address | The default 404 page. | Partly |
| Search engines | Title, description and share image are set. No robots.txt or sitemap was seen. | Partly |
| Site claims and the app | The site describes Apple Health sources that the app does not read yet. | Not handled |
| Unused files | Eight Lottie files in `public/art/fitness` are shipped but no longer used. | Not handled |
| Help and legal pages | Privacy, terms, disclaimer and help exist. Their wording and contact details were not reviewed. | Not checked |

## What I did not check

This audit is a code read. These are the limits of it.

- **Nothing was run.** No phone, no simulator, no live server. Every "handled" row means the code has a path for it, not that I watched it work.
- **Screens were sampled, not read in full.** I read the sync layer, the services, the main models and the server end to end. Of the view files I read the content view, intro, splash and parts of profile. Empty states, input limits and layout on small phones are mostly "not checked" for that reason.
- **Server reading rules.** The extraction code (units, value formats, test-name matching) was read in an earlier pass, and I did not re-verify each rule for this document.
- **Server tests and migrations.** I did not run `make test` or read the Alembic migrations.
- **Storage and encryption details.** Key rotation and the S3 path in `storage.py` were not traced.
- **Diagnostics.** What the crash reporter sends was not reviewed for personal data.
- **Legal text.** Privacy policy, terms and the medical disclaimer were not reviewed against the DPDP Act or App Store rules.
- **The working copy is moving.** Files such as `AppConfig.swift` and `IdempotencyKeys.swift` appeared while I was reading, and TODO.md and checklist.md are behind the code in places (account linking and Apple revoke are built on the server though still listed as to-do). A row may already be out of date.
