"""The demo account's watch numbers. Until the app reads Apple Health these stand in
for it: one `metric_day` record per date and one `metrics` record with today's detail.

The daily series is a smooth, made-up pattern that depends only on the date, so the
same day always has the same numbers and nothing in it can fake a link with the
person's own logs."""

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
    "overnight": [
        {
            "name": "Sleeping heart rate",
            "value": "54",
            "unit": "bpm",
            "normal": "Lowest 49",
            "status": "Normal",
            "symbol": "heart.fill",
            "color": "red",
            "week": [56, 55, 57, 54, 55, 53, 54],
        },
        {
            "name": "HRV",
            "value": "52",
            "unit": "ms",
            "normal": "Your usual 44–55",
            "status": "Good",
            "symbol": "waveform.path.ecg",
            "color": "purple",
            "week": [47, 49, 44, 53, 50, 51, 52],
        },
        {
            "name": "Breathing",
            "value": "13.8",
            "unit": "/min",
            "normal": "Your usual 13–15",
            "status": "Normal",
            "symbol": "lungs.fill",
            "color": "blue",
            "week": [14.1, 13.9, 14.4, 13.7, 14.0, 13.8, 13.8],
        },
        {
            "name": "Blood oxygen",
            "value": "97",
            "unit": "%",
            "normal": "Above 95%",
            "status": "Normal",
            "symbol": "drop.fill",
            "color": "orange",
            "week": [97, 96, 97, 98, 97, 97, 97],
        },
    ],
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
            "name": "Wrist temperature",
            "value": "+0.2",
            "unit": "°C",
            "normal": "vs your baseline",
            "status": "Normal",
            "symbol": "thermometer.medium",
            "color": "yellow",
            "week": [0.1, -0.1, 0.0, 0.3, 0.1, 0.2, 0.2],
        },
        {
            "name": "VO₂ max",
            "value": "42.1",
            "unit": "ml/kg·min",
            "normal": "Above average for your age",
            "status": "Good",
            "symbol": "figure.run",
            "color": "green",
            "week": [41.6, 41.7, 41.8, 41.8, 41.9, 42.0, 42.1],
        },
    ],
}
