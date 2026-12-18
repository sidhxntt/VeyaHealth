"""The demo account's watch numbers. Until the app reads Apple Health these stand in
for it: one `metric_day` record per date and one `metrics` record with today's detail.

The daily series is a smooth, made-up pattern that depends only on the date, so the
same day always has the same numbers and nothing in it can fake a link with the
person's own logs."""

import copy
import math
from datetime import date, timedelta

# How far back and ahead of today the seed keeps days filled in. Back covers the
# yearly charts and the 90-day score history; ahead covers a demo left running.
DAYS_BACK = 400
DAYS_AHEAD = 60


def _round(value: float) -> float:
    # Halves away from zero, like Swift's `rounded()` (Python's round() goes to even).
    return float(math.floor(value + 0.5)) if value >= 0 else -float(math.floor(-value + 0.5))


def _sleep_hours(n: float) -> float:
    return 7.0 + 0.6 * math.sin(n * 0.9) + 0.35 * math.cos(n * 2.3)


def day_values(day: date) -> dict[str, float]:
    """Sleep (hours, to the quarter), steps and resting heart rate (bpm) for one date."""
    # The app counted days the way Foundation does (1 January of year 1 is day 1 there,
    # day 2 for Python's toordinal).
    n = float(day.toordinal() - 1)
    steps = 7500 + 2600 * math.sin(n * 0.7 + 1) + 900 * math.cos(n * 1.9)
    # Resting heart rate rises a little after a short night.
    resting = 61 + 2.5 * math.sin(n * 1.3) + (2.5 if _sleep_hours(n - 1) < 6.5 else 0)
    return {"sleep": _round(_sleep_hours(n) * 4) / 4, "steps": _round(steps), "restingHeartRate": _round(resting)}


def days_around(today: date) -> list[date]:
    return [today + timedelta(days=offset) for offset in range(-DAYS_BACK, DAYS_AHEAD + 1)]


def _clock(minutes: float) -> str:
    """Minutes since midnight as the app writes a time: "6:16 AM"."""
    total = int(_round(minutes)) % (24 * 60)
    hour, minute = divmod(total, 60)
    return f"{hour % 12 or 12}:{minute:02d} {'AM' if hour < 12 else 'PM'}"


def today_detail(today: date) -> dict:
    """`TODAY` with the numbers the daily series also holds made to agree with it: last night's sleep, today's
    steps and resting heart rate, and the six days before. They were fixed, so Daily Metrics said 7h 42m, 10,148
    steps and 58 bpm beside the 7h 0m, other steps and 60 bpm that Home and Today at a glance read from
    `day_values`. The lists that say the same thing twice (the rings and the goal bars) are made to agree too."""
    detail = copy.deepcopy(TODAY)
    week = [day_values(today - timedelta(days=offset)) for offset in range(6, -1, -1)]
    now = week[-1]

    # Sleep: the total, the stages in the same shares, the week's nights and the time awake again.
    minutes = int(_round(now["sleep"] * 60))
    stages = [stage for stage in detail["stageShares"] if stage["name"] != "Awake"]
    awake = sum(stage["minutes"] for stage in detail["stageShares"] if stage["name"] == "Awake")
    before = sum(stage["minutes"] for stage in stages)
    for stage in stages:
        stage["minutes"] = int(_round(stage["minutes"] * minutes / before))
    # Rounding's remainder goes to the longest stage, so the stages still add up to the total.
    max(stages, key=lambda stage: stage["minutes"])["minutes"] += minutes - sum(stage["minutes"] for stage in stages)
    detail["sleep"]["totalMinutes"] = minutes
    for night, values in zip(detail["nights"], week, strict=True):
        night["hours"] = values["sleep"]
        night["wake"] = round(night["bedtime"] + values["sleep"] + awake / 60, 2)
    detail["wakeTime"] = _clock(detail["nights"][-1]["bedtime"] * 60 + minutes + awake)

    # Steps: the week, today's hours in the same shape, the goal bar (10,000 a day) and the distance.
    steps = int(now["steps"])
    detail["weekSteps"] = [int(values["steps"]) for values in week]
    hourly = detail["hourlySteps"]
    scale = steps / sum(hourly)
    hourly[:] = [int(_round(count * scale)) for count in hourly]
    hourly[hourly.index(max(hourly))] += steps - sum(hourly)
    detail["distanceKm"] = round(steps * 0.00075, 1)

    # The goal bars say what the rings say.
    rings = {ring["name"]: min(1.0, round(ring["value"] / ring["goal"], 2)) for ring in detail["activityRings"]}
    for goal in detail["activity"]:
        name = goal["name"].replace("\n", " ")
        if name == "Steps":
            goal["progress"] = min(1.0, round(steps / 10000, 2))
        elif name == "Active energy":
            goal["progress"] = rings["Move"]
        elif name == "Exercise time":
            goal["progress"] = rings["Exercise"]
        elif name == "Stand hours":
            goal["progress"] = rings["Stand"]

    # Resting heart rate: today's and the week's.
    for vital in detail["vitalTrends"]:
        if vital["name"] == "Resting heart rate":
            vital["value"] = str(int(now["restingHeartRate"]))
            vital["week"] = [int(values["restingHeartRate"]) for values in week]
    return detail


# Today's detail for the Daily Metrics tabs. Colours are `Theme.Metric` names.
TODAY: dict = {
    "sleep": {"totalMinutes": 462, "goalMinutes": 540, "efficiency": 0.86, "consistency": 0.93},
    "activity": [
        {"name": "Steps", "progress": 0.68, "color": "blue"},
        {"name": "Active\nenergy", "progress": 0.84, "color": "orange"},
        {"name": "Exercise\ntime", "progress": 0.42, "color": "purple"},
        {"name": "Stand\nhours", "progress": 0.58, "color": "red"},
        {"name": "Distance", "progress": 0.74, "color": "yellow"},
    ],
    # Two points a month, January to July; April's peak highlighted.
    "heartRate": {
        "resting": [62, 60, 63, 58, 61, 59, 64, 60, 58, 62, 60, 59, 61],
        "active": [82, 86, 80, 90, 84, 96, 121, 98, 92, 106, 94, 99, 96],
        "months": ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul"],
        "highlight": 6,
    },
    # Last night, one stage per 15 minutes: 0 deep, 1 core, 2 REM, 3 awake.
    "hypnogram": [1, 1, 0, 0, 0, 1, 2, 1, 1, 0, 0, 1, 1, 2, 2, 1, 1, 0, 1, 1, 2, 2, 3, 1, 1, 2, 2, 1, 1, 2, 2, 1],
    "bedtime": "11:02 PM",
    "wakeTime": "6:58 AM",
    "fellAsleepIn": 14,
    "awakenings": 2,
    "stageShares": [
        {"name": "Deep", "minutes": 88, "color": "green"},
        {"name": "Core", "minutes": 240, "color": "yellow"},
        {"name": "REM", "minutes": 134, "color": "purple"},
        {"name": "Awake", "minutes": 14, "color": "orange"},
    ],
    # The last 7 nights, oldest first. Bedtime and wake on a clock that runs past
    # midnight: 23.5 is 11:30 PM, 30.75 is 6:45 AM.
    "nights": [
        {"hours": 6.9, "bedtime": 23.4, "wake": 30.6},
        {"hours": 7.4, "bedtime": 23.0, "wake": 30.7},
        {"hours": 6.5, "bedtime": 24.1, "wake": 30.9},
        {"hours": 8.1, "bedtime": 22.8, "wake": 31.2},
        {"hours": 7.0, "bedtime": 23.6, "wake": 30.9},
        {"hours": 7.8, "bedtime": 23.2, "wake": 31.3},
        {"hours": 7.7, "bedtime": 23.03, "wake": 30.97},
    ],
    # Measured during last night's sleep, as the app reads them from Apple Health (names match HealthReadings).
    "overnight": [
        {
            "name": "Heart rate asleep",
            "value": "54",
            "unit": "bpm",
            "normal": "Average while asleep",
            "status": "",
            "symbol": "heart.fill",
            "color": "red",
            "week": [56, 55, 57, 54, 55, 53, 54],
        },
        {
            "name": "Breathing asleep",
            "value": "13.8",
            "unit": "/min",
            "normal": "Typical 12–20",
            "status": "",
            "symbol": "lungs.fill",
            "color": "blue",
            "week": [14.1, 13.9, 14.4, 13.7, 14.0, 13.8, 13.8],
        },
        {
            "name": "Blood oxygen asleep",
            "value": "97",
            "unit": "%",
            "normal": "Typical 95–100",
            "status": "",
            "symbol": "drop.fill",
            "color": "orange",
            "week": [97, 96, 97, 98, 97, 97, 97],
        },
        {
            "name": "Wrist temperature",
            "value": "+0.2",
            "unit": "°C",
            "normal": "Against your usual",
            "status": "",
            "symbol": "thermometer.medium",
            "color": "orange",
            "week": [36.1, 35.9, 36.0, 36.3, 36.1, 36.2, 36.2],
        },
        {
            "name": "Breathing disturbances",
            "value": "3.4",
            "unit": "/h",
            "normal": "While asleep",
            "status": "",
            "symbol": "lungs",
            "color": "purple",
            "week": [3.1, 2.8, 3.6, 3.0, 2.9, 3.3, 3.4],
        },
    ],
    # Veya's sleep score for last night and the week's (oldest first): duration 50, bedtime 30, interruptions 20.
    "sleepScore": {"total": 91, "duration": 43, "bedtime": 30, "interruptions": 18, "week": [78, 84, 66, 88, 80, 86, 91]},
    # The watch's rings come from its own summary.
    "ringsFromWatch": True,
    "activityRings": [
        {"name": "Move", "value": 486, "goal": 580, "unit": "kcal", "color": "orange"},
        {"name": "Exercise", "value": 24, "goal": 30, "unit": "min", "color": "green"},
        {"name": "Stand", "value": 9, "goal": 12, "unit": "h", "color": "blue"},
    ],
    # Steps per hour today, midnight first.
    "hourlySteps": [0, 0, 0, 0, 0, 0, 120, 860, 1240, 420, 380, 610, 940, 520, 310, 450, 680, 1480, 1150, 640, 280, 90, 0, 0],
    # The last 7 days, oldest first.
    "weekSteps": [8420, 11260, 6310, 9870, 12040, 7550, 10148],
    "flightsClimbed": 9,
    "distanceKm": 7.6,
    "workouts": [
        {
            "name": "Morning ride",
            "detail": "32 min · 8.4 km · 245 kcal",
            "time": "7:12 AM",
            "symbol": "figure.outdoor.cycle",
            "color": "orange",
        },
        {"name": "Strength", "detail": "18 min · avg 112 bpm · 96 kcal", "time": "1:05 PM", "symbol": "dumbbell.fill", "color": "purple"},
        {"name": "Evening walk", "detail": "28 min · 2.6 km · 118 kcal", "time": "6:40 PM", "symbol": "figure.walk", "color": "green"},
    ],
    # Heart rate through today, one reading an hour, midnight first.
    "heartToday": [56, 54, 53, 52, 53, 55, 62, 98, 121, 84, 76, 74, 80, 78, 72, 75, 79, 104, 92, 82, 74, 68, 62, 58],
    "vitalTrends": [
        {
            "name": "Resting heart rate",
            "value": "58",
            "unit": "bpm",
            "normal": "Normal 50–70",
            "status": "Normal",
            "symbol": "heart.fill",
            "color": "red",
            "week": [60, 59, 61, 58, 59, 57, 58],
        },
        {
            "name": "Heart rate variability",
            "value": "46",
            "unit": "ms",
            "normal": "Your usual 40–55",
            "status": "Normal",
            "symbol": "waveform.path.ecg",
            "color": "purple",
            "week": [44, 47, 41, 49, 45, 48, 46],
        },
        {
            "name": "Blood oxygen",
            "value": "98",
            "unit": "%",
            "normal": "Normal 95–100",
            "status": "Normal",
            "symbol": "drop.fill",
            "color": "orange",
            "week": [97, 98, 97, 98, 98, 97, 98],
        },
        {
            "name": "Respiratory rate",
            "value": "14",
            "unit": "/min",
            "normal": "Normal 12–20",
            "status": "Normal",
            "symbol": "lungs.fill",
            "color": "blue",
            "week": [14, 15, 14, 14, 13, 14, 14],
        },
        {
            "name": "Walking heart rate",
            "value": "96",
            "unit": "bpm",
            "normal": "Average while walking",
            "status": "",
            "symbol": "figure.walk",
            "color": "red",
            "week": [98, 97, 99, 95, 96, 97, 96],
        },
        {
            "name": "Heart rate recovery",
            "value": "28",
            "unit": "bpm",
            "normal": "Drop 1 min after a workout · today",
            "status": "",
            "symbol": "arrow.down.heart.fill",
            "color": "red",
            "week": [],
        },
        {
            "name": "Cardio fitness",
            "value": "42.1",
            "unit": "VO₂ max",
            "normal": "Measured 4 Dec",
            "status": "",
            "symbol": "figure.run",
            "color": "green",
            "week": [41.6, 41.7, 41.8, 41.8, 41.9, 42.0, 42.1],
        },
        {
            "name": "Blood pressure",
            "value": "118/76",
            "unit": "mmHg",
            "normal": "Under 120/80 · 5 Dec",
            "status": "Normal",
            "symbol": "heart.text.square.fill",
            "color": "red",
            "week": [],
        },
        {
            "name": "Blood glucose",
            "value": "104",
            "unit": "mg/dL",
            "normal": "Latest reading · today",
            "status": "",
            "symbol": "drop.halffull",
            "color": "purple",
            "week": [98, 112, 101, 96, 108, 99, 104],
        },
        {
            "name": "Body temperature",
            "value": "36.7",
            "unit": "°C",
            "normal": "Typical 36.1–37.2 · 2 Dec",
            "status": "Normal",
            "symbol": "thermometer.medium",
            "color": "orange",
            "week": [],
        },
        {
            "name": "AFib history",
            "value": "Under 2",
            "unit": "%",
            "normal": "Time in AFib · week of 30 Nov",
            "status": "",
            "symbol": "waveform.path.ecg.rectangle.fill",
            "color": "red",
            "week": [],
        },
    ],
    # The watch's heart alerts in the last 30 days (made up, so every kind shows in the demo).
    "heartAlerts": [
        {
            "name": "High heart rate",
            "detail": "Above your alert while resting",
            "symbol": "arrow.up.heart.fill",
            "color": "red",
            "count": 2,
        },
        {"name": "Low heart rate", "detail": "Below your alert", "symbol": "arrow.down.heart.fill", "color": "red", "count": 1},
        {
            "name": "Irregular rhythm",
            "detail": "Possible AFib, worth showing your doctor",
            "symbol": "waveform.path.ecg",
            "color": "red",
            "count": 1,
        },
        {
            "name": "Sleep apnoea",
            "detail": "Signs of breathing disturbances while asleep",
            "symbol": "lungs.fill",
            "color": "red",
            "count": 1,
        },
    ],
    # Today's other activity numbers.
    "activityMore": [
        {
            "name": "Resting energy",
            "value": "1,642",
            "unit": "kcal",
            "normal": "Burned at rest",
            "status": "",
            "symbol": "bed.double.fill",
            "color": "orange",
            "week": [],
        },
        {
            "name": "Stand",
            "value": "214",
            "unit": "min",
            "normal": "Time standing",
            "status": "",
            "symbol": "figure.stand",
            "color": "blue",
            "week": [],
        },
        {
            "name": "Move time",
            "value": "68",
            "unit": "min",
            "normal": "Moving today",
            "status": "",
            "symbol": "figure.walk.motion",
            "color": "orange",
            "week": [],
        },
        {
            "name": "Cycling",
            "value": "8.4",
            "unit": "km",
            "normal": "Distance today",
            "status": "",
            "symbol": "figure.outdoor.cycle",
            "color": "green",
            "week": [],
        },
        {
            "name": "Swimming",
            "value": "600",
            "unit": "m",
            "normal": "Distance today",
            "status": "",
            "symbol": "figure.pool.swim",
            "color": "blue",
            "week": [],
        },
        {
            "name": "Physical effort",
            "value": "3.2",
            "unit": "METs",
            "normal": "Average today",
            "status": "",
            "symbol": "bolt.heart.fill",
            "color": "purple",
            "week": [],
        },
        {
            "name": "Daylight",
            "value": "46",
            "unit": "min",
            "normal": "Time outdoors in daylight",
            "status": "",
            "symbol": "sun.max.fill",
            "color": "yellow",
            "week": [],
        },
    ],
    # Measured while walking with the iPhone.
    "mobility": [
        {
            "name": "Walking speed",
            "value": "4.9",
            "unit": "km/h",
            "normal": "Your usual pace",
            "status": "",
            "symbol": "figure.walk",
            "color": "green",
            "week": [1.34, 1.36, 1.33, 1.37, 1.35, 1.36, 1.36],
        },
        {
            "name": "Step length",
            "value": "71",
            "unit": "cm",
            "normal": "Average stride",
            "status": "",
            "symbol": "shoeprints.fill",
            "color": "blue",
            "week": [0.70, 0.71, 0.70, 0.72, 0.71, 0.71, 0.71],
        },
        {
            "name": "Walking asymmetry",
            "value": "3.2",
            "unit": "%",
            "normal": "Typical under 10",
            "status": "Normal",
            "symbol": "arrow.left.and.right",
            "color": "purple",
            "week": [3.5, 3.1, 3.4, 2.9, 3.3, 3.0, 3.2],
        },
        {
            "name": "Double support time",
            "value": "27.4",
            "unit": "%",
            "normal": "Typical 20–40",
            "status": "Normal",
            "symbol": "figure.stand.line.dotted.figure.stand",
            "color": "yellow",
            "week": [27.9, 27.6, 28.1, 27.2, 27.5, 27.3, 27.4],
        },
        {
            "name": "Walking steadiness",
            "value": "92",
            "unit": "%",
            "normal": "Measured 1 Dec",
            "status": "OK",
            "symbol": "figure.walk.diamond.fill",
            "color": "green",
            "week": [],
        },
        {
            "name": "Stair speed up",
            "value": "0.48",
            "unit": "m/s",
            "normal": "Measured 5 Dec",
            "status": "",
            "symbol": "figure.stairs",
            "color": "orange",
            "week": [],
        },
        {
            "name": "Stair speed down",
            "value": "0.55",
            "unit": "m/s",
            "normal": "Measured 5 Dec",
            "status": "",
            "symbol": "figure.stairs",
            "color": "orange",
            "week": [],
        },
        {
            "name": "Six-minute walk",
            "value": "560",
            "unit": "m",
            "normal": "Estimated 29 Nov",
            "status": "",
            "symbol": "figure.walk.circle.fill",
            "color": "green",
            "week": [],
        },
    ],
    # Mindfulness, hearing and water.
    "mindHearing": [
        {
            "name": "Mindful minutes",
            "value": "42",
            "unit": "min",
            "normal": "This week",
            "status": "",
            "symbol": "brain.head.profile",
            "color": "green",
            "week": [5, 10, 0, 8, 6, 3, 10],
        },
        {
            "name": "State of Mind",
            "value": "Pleasant",
            "unit": "",
            "normal": "Logged today",
            "status": "",
            "symbol": "face.smiling",
            "color": "purple",
            "week": [],
        },
        {
            "name": "Noise level",
            "value": "68",
            "unit": "dB",
            "normal": "Under 80 is OK",
            "status": "OK",
            "symbol": "ear.fill",
            "color": "yellow",
            "week": [66, 71, 64, 69, 72, 65, 68],
        },
        {
            "name": "Headphone level",
            "value": "72",
            "unit": "dB",
            "normal": "Under 80 is OK",
            "status": "OK",
            "symbol": "headphones",
            "color": "blue",
            "week": [70, 74, 69, 73, 75, 71, 72],
        },
        {
            "name": "Water",
            "value": "1.6",
            "unit": "L",
            "normal": "Logged today in Apple Health",
            "status": "",
            "symbol": "drop.fill",
            "color": "blue",
            "week": [2.1, 1.8, 2.4, 1.9, 2.2, 2.0, 1.6],
        },
    ],
}
