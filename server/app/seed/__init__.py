"""Local demo data: one account the simulator signs into (demo@veyahealth.app, through
/v1/auth/dev), with everything the app shows: symptom notes, lab reports and
prescriptions (with their pages), medicines and a week of doses, goals and checks,
running and past challenges, the profile and settings, the watch numbers, and My Fitness (six
months of food, weigh-ins and workouts, fitness goals, challenges and a recipe: see `fitness.py`).

The records live in `demo.json` exactly as the app syncs them, with dates relative to
its `anchor` day: seeding moves every date forward by the days since then, so "two
days ago" stays two days ago. Document pages are drawn here from each document's
text, and watch numbers are worked out per date (see `metrics.py`).

    python -m app.seed             add what's missing (what `make up` runs)
    python -m app.seed --reset     put the demo account back to demo.json (`make seed`)
    python -m app.seed export      write the demo account as it is now into demo.json
    python -m app.seed wipe        empty the demo account but keep the user (--reset refills it)
    python -m app.seed fitness     write only My Fitness's records, keeping everything else (`make seed-fitness`)
"""
