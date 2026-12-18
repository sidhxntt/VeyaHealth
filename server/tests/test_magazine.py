import json
from datetime import UTC, date, datetime

import pytest
from httpx import AsyncClient

from app.services import magazine
from tests.conftest import bearer


def story(url: str, kind: str = "trend", headline: str = "A headline about health") -> dict:
    return {
        "kind": kind,
        "kicker": "Heart health",
        "headline": headline,
        "dek": "One sentence about India.",
        "body": ["A paragraph.", "  Another   paragraph. "],
        "takeaway": "Walk after meals.",
        "source": {"name": "WHO", "url": url, "published": "2026-12-01"},
    }


FOUND = {"https://www.who.int/news/item/1", "http://icmr.gov.in/report/", "https://nhs.uk/conditions/x#top"}


def test_only_stories_from_pages_the_search_found_are_kept() -> None:
    now = datetime(2026, 12, 7, 6, tzinfo=UTC)
    data = {
        "title": "This week",
        "stories": [
            story("https://who.int/news/item/1"),  # www and https differ: the same page
            story("https://icmr.gov.in/report"),  # a trailing slash: the same page
            story("https://www.nhs.uk/conditions/x", kind="fact"),  # a fragment: the same page
            story("https://example.com/made-up"),  # never returned by a search: dropped
            story("https://who.int/news/item/1", kind="opinion"),  # not a trend or a fact: dropped
            "not a story",
        ],
    }
    issue = magazine.keep(data, FOUND, date(2026, 12, 7), now)
    assert issue is not None and [s.source.url for s in issue.stories] == [
        "https://who.int/news/item/1",
        "https://icmr.gov.in/report",
        "https://www.nhs.uk/conditions/x",
    ]
    assert issue.stories[0].body == ["A paragraph.", "Another paragraph."]
    # Fewer than three sourced stories: no issue at all.
    assert magazine.keep({"stories": [story("https://who.int/news/item/1")]}, FOUND, date(2026, 12, 7), now) is None


def test_a_takeaway_never_suggests_taking_something() -> None:
    now = datetime(2026, 12, 7, 6, tzinfo=UTC)
    pill = story("https://who.int/news/item/1") | {"takeaway": "Try a melatonin supplement before bed."}
    remedy = story("http://icmr.gov.in/report/") | {"takeaway": "Take an ayurvedic remedy for the cough."}
    asked = story("https://nhs.uk/conditions/x#top") | {"takeaway": "Ask your doctor whether you need a vitamin D test."}
    habit = story("https://who.int/news/item/1") | {"takeaway": "Walk for 10 minutes after each meal."}
    data = {"stories": [pill, remedy, asked, habit, story("https://nhs.uk/conditions/x#top")]}
    issue = magazine.keep(data, FOUND, date(2026, 12, 7), now)
    assert issue is not None
    assert [s.takeaway for s in issue.stories] == [asked["takeaway"], habit["takeaway"], "Walk after meals."]


def test_only_stories_about_india_are_kept() -> None:
    elsewhere = story("https://www.who.int/news/item/1", headline="Hotter summers tied to obesity in US counties") | {
        "dek": "A study of 3,100 counties.",
        "body": ["Researchers looked at weather and weight."],
    }
    data = {"title": "This week", "stories": [elsewhere, *(story(url) for url in sorted(FOUND))]}
    issue = magazine.keep(data, FOUND, date(2026, 12, 7), datetime(2026, 12, 7, tzinfo=UTC))
    assert issue is not None and len(issue.stories) == 3
    assert all("US counties" not in s.headline for s in issue.stories)
    for text in ["ICMR survey: anaemia falls", "Delhi hospitals see more asthma", "Chai with meals and iron in Indians"]:
        assert magazine.about_india(magazine.Story.model_validate(story("https://who.int/x", headline=text) | {"dek": "x"}))
    # A word that merely contains a place's letters doesn't count.
    assert not magazine.about_india(
        magazine.Story.model_validate(story("https://who.int/x", headline="Goals for heart health") | {"dek": "x", "body": ["x"]})
    )


def test_the_model_never_supplies_a_picture() -> None:
    data = {"title": "This week", "stories": [story(url) | {"picture": "https://example.com/x.jpg"} for url in sorted(FOUND)]}
    issue = magazine.keep(data, FOUND, date(2026, 12, 7), datetime(2026, 12, 7, tzinfo=UTC))
    assert issue is not None and all(s.picture is None for s in issue.stories)


def test_a_preview_picture_is_read_from_the_page_head() -> None:
    page = "https://www.thehindu.com/sci-tech/health/story.ece"
    head = '<meta name="twitter:image" content="/img/logo.png"><meta content="/static/a&amp;b.jpg" property="og:image">'
    # The logo is passed over; a relative address is made whole and unescaped.
    assert magazine.preview_picture(head, page) == "https://www.thehindu.com/static/a&b.jpg"
    assert magazine.preview_picture('<meta property="og:image" content="http://x.com/a.jpg">', page) is None
    assert magazine.preview_picture('<meta property="og:image" content="https://x.com/a.svg">', page) is None
    assert magazine.preview_picture("<title>No picture</title>", page) is None


def test_pictures_are_only_fetched_from_the_searched_sites() -> None:
    assert magazine.searched("https://www.who.int/news/item/1")
    assert magazine.searched("https://ncdc.mohfw.gov.in/report")
    assert not magazine.searched("https://notwho.int/x")
    assert not magazine.searched("https://who.int.example.com/x")
    assert not magazine.searched("file:///etc/passwd")


def test_topics_come_only_from_the_list() -> None:
    now = datetime(2026, 12, 7, 6, tzinfo=UTC)
    tagged = story("https://who.int/news/item/1") | {"topics": ["Heart", "heart", "astrology", "sleep", "kidney", "liver"]}
    data = {"stories": [tagged, story("http://icmr.gov.in/report/"), story("https://nhs.uk/conditions/x#top")]}
    issue = magazine.keep(data, FOUND, date(2026, 12, 7), now)
    assert issue is not None
    assert issue.stories[0].topics == ["heart", "sleep", "kidney"] and issue.stories[1].topics == []


def test_weeks_start_on_monday_in_india() -> None:
    assert magazine.week_of(date(2026, 12, 10)) == date(2026, 12, 7)
    # Sunday 20:00 UTC is already Monday in India.
    assert magazine.this_week(datetime(2026, 12, 13, 20, tzinfo=UTC)) == date(2026, 12, 14)


async def test_the_issue_is_written_once_and_served(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    # Nothing written yet: nothing to show, and asking never starts a write (only the worker's schedule does).
    first = (await client.get("/v1/magazine", headers=bearer(user))).json()
    assert first == {"status": "none", "issue": None}
    assert await magazine.latest() == (None, False)

    calls: list = []

    class Model:
        name = "fake"

        async def research(self, system, prompt, domains, max_searches=8, max_tokens=8000):  # type: ignore[no-untyped-def]
            calls.append(domains)
            stories = [story(url, headline=f"Story {n}") for n, url in enumerate(sorted(FOUND))]
            return json.dumps({"title": "Sleep, salt and the flu", "stories": stories}), FOUND

    async def picture(url: str) -> str | None:
        return "https://cdn.who.int/story.jpg" if "who.int" in url else None

    monkeypatch.setattr(magazine, "get_llm", lambda: Model())
    monkeypatch.setattr(magazine, "picture", picture)
    assert (await magazine.write_issue()).startswith("written: 3")
    assert await magazine.write_issue() == "already written" and len(calls) == 1
    # Only trusted health sites are searched.
    assert "who.int" in calls[0] and "icmr.gov.in" in calls[0]

    ready = (await client.get("/v1/magazine", headers=bearer(user))).json()
    assert ready["status"] == "ready" and ready["issue"]["title"] == "Sleep, salt and the flu"
    assert len(ready["issue"]["stories"]) == 3 and ready["issue"]["stories"][0]["source"]["name"] == "WHO"
    # Each story has its source page's picture, or none.
    assert sorted(s["picture"] or "" for s in ready["issue"]["stories"]) == ["", "", "https://cdn.who.int/story.jpg"]
    # Signed out, nothing.
    assert (await client.get("/v1/magazine")).status_code == 401


async def test_without_a_model_nothing_is_written() -> None:
    assert await magazine.write_issue() == "no model"


async def test_a_week_that_keeps_failing_stops_trying(monkeypatch: pytest.MonkeyPatch) -> None:
    calls: list = []

    class Broken:
        name = "fake"

        async def research(self, system, prompt, domains, max_searches=8, max_tokens=8000):  # type: ignore[no-untyped-def]
            calls.append(1)
            return json.dumps({"title": "Too thin", "stories": []}), set()

    monkeypatch.setattr(magazine, "get_llm", lambda: Broken())
    results = [await magazine.write_issue() for _ in range(magazine.TRIES_PER_WEEK + 2)]
    assert results[: magazine.TRIES_PER_WEEK] == ["too few sourced stories"] * magazine.TRIES_PER_WEEK
    assert results[-1] == "tried enough this week" and len(calls) == magazine.TRIES_PER_WEEK
