"""The demo account's My Fitness: six months of a person losing fat steadily, so every My Fitness screen
has something real-looking to show. Food logged meal by meal (Indian home food, the odd weekend treat),
weigh-ins drifting from 84 to about 78 kg, two workout plans with their sessions ticked off, fitness goals
and checks, three fitness challenges (one passed, two running), a recipe, and My Fitness turned on in the
profile with a diet plan chosen.

Like the watch numbers (`metrics.py`) it is made here, not read from demo.json: dates are relative to the
day it runs and every record's id comes from its date and place, so seeding again only adds the days that
are new. The food uses the app's own nutrition figures (its Foods.json), so totals match what the app
would log. The choices are pseudo-random but seeded by the date: the same day always gets the same meals."""

# Pseudo-random on purpose: made-up demo days, seeded by date so each day is always the same.
# ruff: noqa: S311

import json
import math
import random
import uuid
from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from app.seed import days as day_keys

# Days are the person's (India). The app stores a day as a day key (noon UTC of its date, see days.py) and
# moments in UTC.
TZ = ZoneInfo("Asia/Kolkata")
NAMESPACE = uuid.UUID("5f0c7a3e-9d2b-4c1e-8a7f-3b6d2e1f4a90")
# How far back the food, weigh-ins and workouts go (the history's 6-month view).
DAYS_BACK = 182
START_KG = 84.0
END_KG = 78.2
GOAL_KG = 74.0

# From the app's Foods.json: name, kcal, protein, carbs, fat, fibre, sugar (g), sodium (mg), saturated fat (g)
# per 100 g.
FOODS: dict[str, tuple] = {
    "dish:poha": ("Poha", 201, 4.1, 31.2, 6.7, 1.4, 1.0, 392, 0.8),
    "dish:upma": ("Upma", 125, 3.8, 18.3, 4.0, 1.6, 0.9, 262, 0.4),
    "dish:idli": ("Idli", 145, 4.7, 30.1, 0.4, 2.2, 0.0, 240, 0.1),
    "dish:sambar": ("Sambar", 59, 2.5, 9.1, 1.6, 2.2, 1.5, 338, 0.2),
    "dish:besan-chilla": ("Besan chilla", 208, 9.7, 26.3, 7.0, 4.6, 2.0, 360, 0.7),
    "dish:masala-omelette": ("Masala omelette", 152, 10.0, 2.4, 11.2, 0.5, 1.2, 290, 3.0),
    "pick:bread-whole-wheat": ("Bread, whole wheat", 252, 12.4, 42.7, 3.5, 6.0, 4.4, 450, 0.7),
    "pick:oats-dry": ("Oats, dry", 379, 13.2, 67.7, 6.5, 10.1, 1.0, 6, 1.1),
    "pick:milk-toned-2": ("Milk, toned (2%)", 50, 3.3, 4.8, 2.0, 0.0, 5.1, 47, 1.3),
    "pick:banana": ("Banana", 89, 1.1, 22.8, 0.3, 2.6, 12.2, 1, 0.1),
    "pick:curd-dahi": ("Curd / dahi", 61, 3.5, 4.7, 3.2, 0.0, 4.7, 46, 2.1),
    "dish:chai": ("Masala chai with sugar", 56, 1.6, 8.6, 1.8, 0.0, 8.0, 22, 1.1),
    "dish:roti": ("Roti / chapati (no ghee)", 243, 9.4, 51.4, 1.8, 7.5, 0.4, 340, 0.3),
    "dish:dal-tadka": ("Dal tadka (toor)", 79, 3.9, 11.9, 2.0, 3.0, 0.9, 260, 0.3),
    "dish:mix-veg": ("Mixed veg sabzi", 85, 2.2, 10.2, 4.4, 3.0, 3.6, 290, 0.6),
    "pick:rice-white-cooked": ("Rice, white, cooked", 130, 2.7, 28.2, 0.3, 0.4, 0.1, 1, 0.1),
    "dish:rajma": ("Rajma", 118, 5.1, 15.3, 4.5, 4.6, 1.4, 300, 0.6),
    "pick:salad-greens": ("Salad greens", 15, 1.4, 2.9, 0.1, 1.3, 0.8, 28, 0.0),
    "dish:chicken-curry": ("Chicken curry", 118, 13.2, 3.2, 5.6, 0.7, 1.4, 310, 1.2),
    "pick:cucumber": ("Cucumber", 15, 0.7, 3.6, 0.1, 0.5, 1.7, 2, 0.0),
    "dish:veg-pulao": ("Veg pulao", 138, 2.5, 24.1, 3.4, 1.6, 1.2, 250, 0.6),
    "dish:raita": ("Raita", 48, 2.7, 4.4, 2.3, 0.4, 3.4, 140, 1.4),
    "dish:chole": ("Chole / chana masala", 101, 4.0, 13.3, 3.9, 4.1, 1.8, 300, 0.5),
    "dish:bhindi": ("Bhindi masala", 104, 2.1, 9.2, 7.4, 3.4, 2.0, 280, 0.9),
    "pick:biscuits-plain-graham": ("Biscuits, plain (graham)", 430, 6.7, 76.8, 10.6, 3.4, 24.8, 459, 1.6),
    "dish:sprouts-salad": ("Sprouts salad", 29, 2.3, 5.9, 0.2, 1.6, 2.1, 110, 0.0),
    "pick:peanuts-roasted": ("Peanuts, roasted", 599, 28.0, 15.3, 52.5, 9.4, 4.2, 6, 7.3),
    "pick:apple": ("Apple", 52, 0.3, 13.8, 0.2, 2.4, 10.4, 1, 0.0),
    "dish:dhokla": ("Dhokla", 170, 7.5, 21.9, 5.7, 2.3, 4.0, 470, 0.6),
    "dish:samosa": ("Samosa", 314, 4.3, 32.1, 18.9, 2.8, 1.6, 420, 3.9),
    "dish:palak-paneer": ("Palak paneer", 157, 8.2, 4.1, 12.5, 1.6, 1.4, 320, 5.6),
    "dish:khichdi": ("Khichdi", 100, 3.1, 16.4, 2.4, 1.9, 0.5, 240, 0.9),
    "dish:egg-curry": ("Egg curry", 121, 7.3, 2.9, 8.9, 0.6, 1.4, 300, 2.1),
    "dish:chicken-tikka": ("Chicken tikka / tandoori", 188, 26.3, 1.3, 8.0, 0.3, 0.6, 450, 2.1),
    "dish:fish-curry": ("Fish curry", 113, 13.1, 2.8, 5.7, 0.6, 1.2, 330, 1.4),
    "dish:moong-dal": ("Moong dal", 77, 4.1, 11.4, 1.9, 2.9, 0.8, 240, 0.3),
    "pick:greek-yogurt": ("Greek yogurt", 97, 9.0, 4.0, 5.0, 0.0, 4.0, 35, 2.4),
    "pick:almonds": ("Almonds", 579, 21.1, 21.6, 49.9, 12.5, 4.4, 1, 3.8),
    "pick:pizza-cheese": ("Pizza, cheese", 268, 10.4, 32.0, 10.6, 2.0, 3.6, 598, 4.6),
    "dish:butter-chicken": ("Butter chicken", 171, 12.9, 4.4, 11.4, 0.8, 2.5, 370, 5.2),
    "pick:naan": ("Naan", 291, 9.6, 50.6, 5.7, 2.2, 3.6, 465, 1.3),
    "dish:aloo-paratha": ("Aloo paratha", 229, 5.5, 33.9, 8.0, 3.7, 1.3, 330, 1.2),
    "dish:lassi": ("Lassi, sweet", 85, 3.2, 13.4, 2.1, 0.0, 12.8, 44, 1.3),
    "pick:papaya": ("Papaya", 43, 0.5, 10.8, 0.3, 1.7, 7.8, 8, 0.1),
    "pick:egg-boiled": ("Egg, boiled", 155, 12.6, 1.1, 10.6, 0.0, 1.1, 124, 3.3),
    "pick:whey-protein": ("Whey protein", 359, 58.1, 29.1, 1.2, 0.0, 9.1, 297, 0.7),
    "pick:coffee-black": ("Coffee, black", 1, 0.1, 0.0, 0.0, 0.0, 0.0, 2, 0.0),
    "dish:chaas": ("Chaas / buttermilk", 20, 1.2, 1.6, 1.1, 0.0, 1.6, 180, 0.7),
    "dish:paneer-tikka": ("Paneer tikka", 245, 14.2, 4.5, 19.1, 0.8, 2.4, 420, 10.6),
    "dish:veg-sandwich": ("Veg sandwich", 160, 4.2, 23.2, 5.7, 2.8, 3.2, 360, 1.6),
    "pick:dark-chocolate": ("Dark chocolate", 598, 7.8, 45.9, 42.6, 10.9, 24.0, 20, 24.5),
    "dish:kheer": ("Kheer", 156, 4.9, 24.0, 4.6, 0.3, 17.0, 60, 2.8),
    "pick:orange": ("Orange", 47, 0.9, 11.8, 0.1, 2.4, 9.4, 0, 0.0),
    "pick:guava": ("Guava", 68, 2.5, 14.3, 0.9, 5.4, 8.9, 2, 0.3),
    "dish:masala-dosa": ("Masala dosa", 155, 3.4, 23.7, 5.3, 2.0, 1.4, 290, 1.1),
}

# A meal: (food, grams, portion as the app writes it).
Meal = list[tuple[str, float, str]]

BREAKFASTS: list[Meal] = [
    [("dish:poha", 225, "1½ plates"), ("dish:chai", 150, "1 cup (150 ml)")],
    [("dish:besan-chilla", 180, "3 chillas"), ("pick:curd-dahi", 100, "1 katori (100 g)")],
    [("dish:masala-omelette", 130, "1 omelette (2 eggs)"), ("pick:bread-whole-wheat", 84, "3 slices"), ("pick:coffee-black", 240, "1 mug")],
    [("pick:oats-dry", 60, "60 g"), ("pick:milk-toned-2", 250, "1 glass (250 ml)"), ("pick:banana", 118, "1 medium banana")],
    [("dish:idli", 160, "4 idlis"), ("dish:sambar", 150, "1 katori (150 g)"), ("dish:chai", 150, "1 cup (150 ml)")],
    [("dish:upma", 300, "1½ bowls"), ("dish:chai", 150, "1 cup (150 ml)")],
    [("pick:greek-yogurt", 150, "1 cup (150 g)"), ("pick:banana", 118, "1 medium banana"), ("pick:almonds", 28, "20 almonds")],
]
WEEKEND_BREAKFASTS: list[Meal] = [
    [("dish:aloo-paratha", 240, "2 parathas"), ("pick:curd-dahi", 100, "1 katori (100 g)"), ("dish:chai", 150, "1 cup (150 ml)")],
    [("dish:masala-dosa", 200, "1 masala dosa"), ("dish:sambar", 150, "1 katori (150 g)"), ("pick:coffee-black", 240, "1 mug")],
]
LUNCHES: list[Meal] = [
    [
        ("dish:roti", 105, "3 rotis"),
        ("dish:dal-tadka", 150, "1 katori (150 g)"),
        ("dish:mix-veg", 150, "1 katori (150 g)"),
        ("pick:curd-dahi", 100, "1 katori (100 g)"),
    ],
    [("pick:rice-white-cooked", 225, "1½ katoris"), ("dish:rajma", 225, "1½ katoris"), ("pick:salad-greens", 72, "2 cups")],
    [("dish:roti", 105, "3 rotis"), ("dish:chicken-curry", 225, "1½ katoris"), ("pick:cucumber", 100, "1/2 cucumber")],
    [("dish:veg-pulao", 300, "1½ plates"), ("dish:raita", 150, "1½ katoris")],
    [("dish:roti", 105, "3 rotis"), ("dish:chole", 150, "1 katori (150 g)"), ("dish:bhindi", 120, "1 katori (120 g)")],
    [
        ("pick:rice-white-cooked", 225, "1½ katoris"),
        ("dish:fish-curry", 150, "1 katori (150 g)"),
        ("dish:moong-dal", 150, "1 katori (150 g)"),
    ],
]
SNACKS: list[Meal] = [
    [("dish:chai", 150, "1 cup (150 ml)"), ("pick:biscuits-plain-graham", 21, "3 biscuits")],
    [("dish:sprouts-salad", 150, "1 bowl (150 g)")],
    [("pick:peanuts-roasted", 30, "1 handful (30 g)"), ("dish:chai", 150, "1 cup (150 ml)")],
    [("pick:apple", 182, "1 medium apple")],
    [("dish:dhokla", 105, "3 pieces"), ("dish:chaas", 250, "1 glass (250 ml)")],
    [("pick:whey-protein", 30, "1 scoop (30 g)"), ("pick:banana", 118, "1 medium banana")],
    [("pick:egg-boiled", 100, "2 eggs"), ("pick:papaya", 145, "1 cup")],
    [("pick:guava", 110, "2 guavas")],
]
DINNERS: list[Meal] = [
    [("dish:roti", 105, "3 rotis"), ("dish:palak-paneer", 150, "1 katori (150 g)"), ("pick:salad-greens", 36, "1 cup")],
    [("dish:khichdi", 400, "2 bowls"), ("pick:curd-dahi", 100, "1 katori (100 g)")],
    [("dish:roti", 105, "3 rotis"), ("dish:egg-curry", 180, "2 eggs with gravy")],
    [("dish:chicken-tikka", 150, "6 pieces (150 g)"), ("dish:roti", 70, "2 rotis"), ("pick:salad-greens", 72, "2 cups")],
    [("pick:rice-white-cooked", 225, "1½ katoris"), ("dish:moong-dal", 150, "1 katori (150 g)"), ("dish:mix-veg", 150, "1 katori (150 g)")],
    [("dish:paneer-tikka", 150, "1 plate (150 g)"), ("dish:moong-dal", 150, "1 katori (150 g)"), ("dish:roti", 35, "1 roti")],
]
# Now and then, on a weekend.
TREATS: list[tuple[str, Meal]] = [
    ("dinner", [("pick:pizza-cheese", 214, "2 slices"), ("dish:chaas", 250, "1 glass (250 ml)")]),
    ("dinner", [("dish:butter-chicken", 150, "1 katori (150 g)"), ("pick:naan", 90, "1 naan")]),
    ("snacks", [("dish:samosa", 90, "1 samosa"), ("dish:chai", 150, "1 cup (150 ml)")]),
    ("snacks", [("dish:kheer", 150, "1 katori (150 g)")]),
    ("snacks", [("pick:dark-chocolate", 20, "2 squares (20 g)")]),
]
FRIED = {"dish:samosa"}
MEAL_TIMES = {"breakfast": (8, 40), "lunch": (13, 35), "snacks": (17, 15), "dinner": (20, 45)}


def today() -> date:
    """The person's today (India), which the generated days count back from."""
    return datetime.now(TZ).date()


def _id(*parts: object) -> str:
    return str(uuid.uuid5(NAMESPACE, ":".join(str(p) for p in parts))).upper()


def _wire(moment: datetime) -> str:
    moment = moment.astimezone(UTC)
    return moment.strftime("%Y-%m-%dT%H:%M:%S.") + f"{moment.microsecond // 1000:03d}Z"


def _at(day: date, hour: int = 0, minute: int = 0) -> str:
    """A moment of the person's day, as the app writes dates."""
    return _wire(datetime.combine(day, time(hour, minute), TZ))


def _key(day: date) -> str:
    """A day as the app stores one (Models/Day.swift)."""
    return day_keys.key(day)


def _reference_seconds(moment: datetime) -> float:
    """A date as Swift's JSONEncoder writes it by default: seconds since 1 January 2001 (UTC)."""
    return (moment - datetime(2001, 1, 1, tzinfo=UTC)).total_seconds()


def _food(day: date, slot: str, index: int, food: str, grams: float, portion: str, minute_offset: int) -> tuple[str, str, dict]:
    name, kcal, protein, carbs, fat, fibre, sugar, sodium, sat = FOODS[food]
    k = grams / 100
    hour, minute = MEAL_TIMES[slot]
    moment = _at(day, hour, min(59, minute + minute_offset))
    payload = {
        "day": _key(day),
        "mealRaw": slot,
        "name": name,
        "foodID": food,
        "grams": grams,
        "portion": portion,
        "calories": round(kcal * k, 1),
        "protein": round(protein * k, 1),
        "carbs": round(carbs * k, 1),
        "fat": round(fat * k, 1),
        "fibre": round(fibre * k, 1),
        "sugar": round(sugar * k, 1),
        "sodium": round(sodium * k, 1),
        "satFat": round(sat * k, 1),
        "sourceRaw": "database",
        "loggedAt": moment,
    }
    return ("food_entry", _id("food", day.isoformat(), slot, index), payload)


def _logged(day: date, today: date) -> bool:
    """The last 45 days are all logged (a streak, and the challenges); before that most days are."""
    if (today - day).days <= 45:
        return True
    return random.Random(day.toordinal() * 7 + 1).random() < 0.82


def foods(today: date) -> list[tuple[str, str, dict]]:
    """Breakfast, lunch, dinner and usually a snack for each logged day up to yesterday."""
    out = []
    for back in range(DAYS_BACK, 0, -1):
        day = today - timedelta(days=back)
        if not _logged(day, today):
            continue
        r = random.Random(day.toordinal())
        weekend = day.weekday() >= 5
        # No fried food in the running No Fried Food challenge (its last 10 days).
        fried_ok = back > 10
        meals: list[tuple[str, Meal]] = [
            ("breakfast", r.choice(WEEKEND_BREAKFASTS if weekend and r.random() < 0.7 else BREAKFASTS)),
            ("lunch", r.choice(LUNCHES)),
        ]
        if r.random() < 0.85:
            meals.append(("snacks", r.choice(SNACKS)))
        if r.random() < 0.4:
            meals.append(("snacks", [("dish:chai", 150, "1 cup (150 ml)")]))
        dinner = r.choice(DINNERS)
        if weekend and r.random() < 0.45:
            slot, treat = r.choice(TREATS)
            if fried_ok or not any(food in FRIED for food, _, _ in treat):
                if slot == "dinner":
                    dinner = treat
                else:
                    meals.append(("snacks", treat))
        meals.append(("dinner", dinner))
        index = 0
        for slot, meal in meals:
            for offset, (food, grams, portion) in enumerate(meal):
                out.append(_food(day, slot, index, food, grams, portion, offset))
                index += 1
    return out


def weights(today: date) -> list[tuple[str, str, dict]]:
    """Weigh-ins on about three mornings a week: 84 kg six months ago, about 78 now, faster at first."""
    out = []
    for back in range(DAYS_BACK, -1, -1):
        day = today - timedelta(days=back)
        r = random.Random(day.toordinal() * 3 + 2)
        if back > 0 and r.random() > 0.42:
            continue
        progress = 1 - back / DAYS_BACK
        kg = START_KG - (START_KG - END_KG) * (1 - (1 - progress) ** 1.6)
        kg += 0.45 * math.sin(day.toordinal() * 1.7) + r.uniform(-0.25, 0.25)
        payload = {
            "day": _at(day, 7, 10),
            "kg": round(kg, 1),
            "bodyFat": round(26.5 - 4.0 * progress + r.uniform(-0.3, 0.3), 1) if back % 14 == 0 else None,
            "waistCm": round(96 - 6 * progress) if back % 28 == 0 else None,
            "sourceRaw": "manual",
            "externalID": "",
        }
        out.append(("weight_entry", _id("weight", day.isoformat()), payload))
    return out


def _exercise(eid: str, name: str, **values: object) -> dict:
    return {"id": eid, "name": name, **values}


# Strength days use only the app's gym set (the 23 machine, cable and Smith machine exercises that have a
# demo; the names are the app's, see WorkoutPlanner), so every Workout row has its figure.
def _sessions(days: dict[int, str], minutes: int) -> list[dict]:
    warmup = [_exercise("march", "Marching on the spot", minutes=3, effort="easy"), _exercise("circles", "Arm circles", seconds=30)]
    cooldown = [_exercise("stretch", "Hamstring and hip stretch", minutes=4)]
    kinds = {
        "strengthA": (
            "strength",
            "Full body A",
            "Legs, push, pull and core",
            [
                _exercise("legpress", "Leg press", sets=3, reps="10", rest=60),
                _exercise(
                    "bench",
                    "Smith machine bench press",
                    sets=3,
                    reps="8–12",
                    rest=60,
                    note="Easier: Lighter bar, stop a little above the chest",
                ),
                _exercise("row", "Seated cable row", sets=3, reps="10", rest=60),
                _exercise("crunch", "Cable crunch", sets=3, reps="12", rest=45),
            ],
        ),
        "strengthB": (
            "strength",
            "Full body B",
            "Hinge, pull, shoulders and core",
            [
                _exercise("rdl", "Smith machine Romanian deadlift", sets=3, reps="10", rest=60),
                _exercise("pulldown", "Lat pulldown", sets=3, reps="10", rest=60),
                _exercise("press", "Machine shoulder press", sets=3, reps="10", rest=60),
                _exercise("kneeraise", "Captain's chair knee raise", sets=3, reps="10", rest=45),
            ],
        ),
        "cardio": (
            "cardio",
            "Brisk walk and intervals",
            "Heart and stamina",
            [
                _exercise("walk", "Brisk walk", minutes=25, effort="you can talk, not sing"),
                _exercise("intervals", "Faster walk", sets=6, seconds=60, rest=60),
            ],
        ),
        "long": (
            "cardio",
            "Long walk or ride",
            "Easy and long",
            [
                _exercise("long", "Walk or cycle", minutes=45, effort="easy pace, you can still talk"),
            ],
        ),
    }
    out = []
    for weekday, key in sorted(days.items()):
        kind, title, focus, main = kinds[key]
        out.append(
            {
                "id": f"{key}-{weekday}",
                "weekday": weekday,
                "kind": kind,
                "title": title,
                "focus": focus,
                "minutes": minutes,
                "warmup": warmup,
                "main": main,
                "cooldown": cooldown,
            }
        )
    return out


# Calendar weekdays (1 = Sunday): the first plan Mon/Wed/Fri, the current one adds a long Saturday.
PLANS = [
    {
        "name": "first",
        "from": DAYS_BACK,
        "to": 22,
        "days": {2: "strengthA", 4: "cardio", 6: "strengthB"},
        "minutes": 30,
        "equipment": "gym",
        "level": "new",
        "likes": ["walking", "strength"],
    },
    {
        "name": "current",
        "from": 21,
        "to": 0,
        "days": {2: "strengthA", 4: "cardio", 6: "strengthB", 7: "long"},
        "minutes": 40,
        "equipment": "gym",
        "level": "some",
        "likes": ["walking", "strength", "cycling"],
    },
]


def workouts(today: date) -> list[tuple[str, str, dict]]:
    """Two plans (the first for five months, the current one for three weeks) and their sessions: most done."""
    out = []
    for plan in PLANS:
        start = today - timedelta(days=plan["from"])
        plan_id = _id("plan", plan["name"])
        sessions = _sessions(plan["days"], plan["minutes"])
        answers = {
            "goal": "fatLoss",
            "level": plan["level"],
            "days": sorted(plan["days"]),
            "minutes": plan["minutes"],
            "equipment": plan["equipment"],
            "likes": plan["likes"],
            "limits": [],
        }
        content = {
            "title": "Fat loss, " + ("three" if len(plan["days"]) == 3 else "four") + " days a week",
            "summary": "Two full-body strength days to keep muscle while the weight comes down, and cardio that builds without wearing you out.",
            "targets": ["150 minutes of activity a week", "Strength on 2 days", "8,000 steps on most days"],
            "sessions": sessions,
            "notes": [],
            # WorkoutPlanner.gymSet: the plan is already on the gym set, so the app leaves it as it is.
            "exerciseSet": 2,
        }
        out.append(
            (
                "workout_plan",
                plan_id,
                {
                    "createdAt": _at(start, 9, 30),
                    "startDate": _key(start),
                    "answersJSON": json.dumps(answers),
                    "contentJSON": json.dumps(content),
                },
            )
        )
        for back in range(plan["from"], plan["to"] - 1, -1):
            day = today - timedelta(days=back)
            if back == 0:
                break
            weekday = (day.isoweekday() % 7) + 1
            session = next((s for s in sessions if s["weekday"] == weekday), None)
            if session is None:
                continue
            done = random.Random(day.toordinal() * 5 + 3).random() < (0.88 if back < 45 else 0.78)
            ticked = [e["id"] for e in session["warmup"] + session["main"] + session["cooldown"]] if done else []
            out.append(
                (
                    "workout_log",
                    _id("workout", day.isoformat()),
                    {
                        "plan": plan_id,
                        "day": _key(day),
                        "sessionID": session["id"],
                        "ticked": ticked,
                        "done": done,
                    },
                )
            )
    return out


def _challenge(key: str, title: str, days: int, start: date, seen: bool, reasons: list[str]) -> tuple[str, str, dict]:
    return (
        "personal_challenge",
        _id("challenge", key),
        {
            "reminderID": _id("reminder", key),
            "kindID": "custom",
            "customTitle": title,
            "goalDays": days,
            "startDate": _key(start),
            "createdAt": _at(start, 9, 0),
            "baseline": 0,
            "target": 0,
            "approachID": "coldTurkey",
            "reasons": reasons,
            "reminderMinute": 21 * 60,
            "goalReduction": 0,
            "bonusDays": 0,
            "streakBonus": 0,
            "bonusRunStart": None,
            "usedRewardIDs": [],
            "resultSeen": seen,
            "abandoned": False,
        },
    )


def challenges(today: date) -> list[tuple[str, str, dict]]:
    """Log Every Meal, passed; No Fried Food and Push-Up Ladder, running."""
    out = []
    plans = [
        ("logEveryMeal", "Log Every Meal", 14, 40, True, ["See what I really eat"], lambda d, i: True),
        ("noFriedFood", "No Fried Food", 21, 9, False, ["Lose the belly", "Feel lighter"], lambda d, i: True),
        ("pushUpLadder", "Push-Up Ladder", 30, 12, False, ["Get stronger"], lambda d, i: i != 5),
    ]
    for key, title, days, ago, seen, reasons, kept in plans:
        start = today - timedelta(days=ago)
        record = _challenge(key, title, days, start, seen, reasons)
        out.append(record)
        for i in range(min(days, ago)):
            day = start + timedelta(days=i)
            out.append(
                (
                    "challenge_log",
                    _id("challenge-log", key, day.isoformat()),
                    {
                        "challenge": record[1],
                        "date": _key(day),
                        "kept": kept(day, i),
                        "restored": False,
                    },
                )
            )
    return out


def goals(today: date) -> list[tuple[str, str, dict]]:
    """Fitness goals and checks (the demo already has two for cardio and endurance)."""
    rows = [
        ("fatLoss", "goal", "Keep workouts at 3 sessions or more every week.", True, 60),
        ("fatLoss", "check", "Alert me if body weight goes above 80 kg.", False, 58),
        ("bodyRecomposition", "goal", "Keep daily protein at 100 g or more on 5 days per week.", True, 30),
        ("bodyRecomposition", "goal", "Keep strength sessions at 2 sessions or more every week.", False, 30),
    ]
    return [
        (
            "personal_goal",
            _id("goal", area, i),
            {
                "areaID": area,
                "kindID": kind,
                "text": text,
                "createdAt": _at(today - timedelta(days=ago), 12, 0),
                "isFromCare": care,
                "reason": "",
            },
        )
        for i, (area, kind, text, care, ago) in enumerate(rows)
    ]


def recipes(today: date) -> list[tuple[str, str, dict]]:
    """One of the person's own recipes (My recipes)."""

    def ingredient(n: int, food: str, grams: float) -> dict:
        name, kcal, protein, carbs, fat, fibre, sugar, sodium, sat = FOODS[food]
        per100 = {
            "calories": kcal,
            "protein": protein,
            "carbs": carbs,
            "fat": fat,
            "fibre": fibre,
            "sugar": sugar,
            "sodium": sodium,
            "satFat": sat,
        }
        return {"id": _id("ingredient", n), "name": name, "foodID": food, "grams": grams, "per100": per100}

    ingredients = [ingredient(1, "dish:moong-dal", 600), ingredient(2, "pick:rice-white-cooked", 300), ingredient(3, "dish:mix-veg", 300)]
    return [
        (
            "food_recipe",
            _id("recipe", "khichdi"),
            {
                "name": "Mum's veg khichdi",
                "ingredientsJSON": json.dumps(ingredients),
                "cookedGrams": 1200,
                "servings": 4,
                "createdAt": _at(today - timedelta(days=50), 19, 0),
            },
        )
    ]


def records(today: date) -> list[tuple[str, str, dict]]:
    """Every generated My Fitness record: (kind, id, payload)."""
    return foods(today) + weights(today) + workouts(today) + challenges(today) + goals(today) + recipes(today)


def ids(today: date) -> set[str]:
    """The ids of the generated records (export leaves these out: the seed makes them again)."""
    return {client_id for _, client_id, _ in records(today)}


def profile(existing: dict | None, today: date) -> dict:
    """The profile with My Fitness on: what's already there is kept, only missing answers are filled in."""
    payload = dict(existing or {})
    details = json.loads(payload.get("profile.details") or "{}")
    for key, value in {"fitnessOn": True, "fitnessGoal": "loseFat", "goalWeightKg": GOAL_KG, "activity": "light", "diet": "nonVeg"}.items():
        details.setdefault(key, value)
    payload["profile.details"] = json.dumps(details, separators=(",", ":"))
    if not payload.get("profile.heightCm"):
        payload["profile.heightCm"] = 175
    # The latest weigh-in, as the app keeps it (the profile said 78.2 beside a 78.7 weigh-in, 18 Dec). Also where an
    # earlier seed filled in the flat `END_KG`; a weight the account set itself is kept.
    if not payload.get("profile.weightKg") or payload.get("profile.weightKg") == END_KG:
        payload["profile.weightKg"] = weights(today)[-1][2]["kg"]
    if not payload.get("profile.birthday"):
        payload["profile.birthday"] = datetime(1996, 4, 6, tzinfo=TZ).timestamp()
    return payload


def settings(existing: dict | None, today: date) -> dict:
    """The settings with a diet plan chosen (Lean Plate, for losing fat), unless one is already there."""
    payload = dict(existing or {})
    if not payload.get("diet.plan"):
        started = datetime.combine(today - timedelta(days=6), time(10, 0), TZ)
        plan = {"kind": "lean", "calories": 1950, "meals": 5, "diet": "nonVeg", "started": _reference_seconds(started)}
        payload["diet.plan"] = json.dumps(plan, separators=(",", ":"))
    return payload
