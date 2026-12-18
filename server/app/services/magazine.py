"""The weekly health magazine (Profile › the magazine icon): one issue a week for everyone, written by the model from
what web search finds that week on trusted health sites, and only about India: India's health news, surprising new
Indian studies and well-established facts most Indians get wrong (a story that isn't about India is dropped). Each
story carries its source page's own preview picture when it has one.

Nothing is made up: the model may only cite pages its own searches returned, and a story whose source address isn't
among them is dropped (`keep`). An issue with fewer than three sourced stories isn't kept, and last week's stays up.
No personal data goes in or comes out. Written by the worker on Monday morning (India time), or when someone opens
the magazine and this week's issue isn't there yet.
"""

import asyncio
import logging
import re
from datetime import UTC, date, datetime, timedelta
from html import unescape
from urllib.parse import urljoin, urlsplit, urlunsplit
from zoneinfo import ZoneInfo

import httpx
from pydantic import BaseModel, Field, ValidationError
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from app.config import get_settings
from app.db import SessionLocal
from app.models import MagazineIssue
from app.services import care, ratelimit
from app.services.llm import LLMError, OfflineLLM, get_llm, metering, parse_json

log = logging.getLogger(__name__)

# Writing an issue searches the web and costs a few minutes and tokens; a week gets at most this many attempts.
TRIES_PER_WEEK = 4

INDIA = ZoneInfo("Asia/Kolkata")

# Only these sites are searched: India's health bodies, its medical journals and research institutes, Indian news
# sites' health pages, and the global journals and bodies where studies of Indians are published (The Lancet's ICMR-
# INDIAB, WHO's India pages, PubMed). A site covers its subdomains (ncdc.mohfw.gov.in). A site that blocks Anthropic's
# crawler fails the whole search (400: "not accessible to our user agent"), so The Hindu, Indian Express, Hindustan
# Times, Mint, NDTV, Times of India / Economic Times, India Today, News18, Firstpost, New Indian Express, The Telegraph
# and Moneycontrol can't be listed (checked 7 Dec 2026).
DOMAINS = [
    # Indian health bodies and research
    "icmr.gov.in",
    "mohfw.gov.in",
    "nhm.gov.in",
    "pib.gov.in",
    "fssai.gov.in",
    "aiims.edu",
    "iips.ac.in",
    # Indian medical journals
    "ijmr.org.in",
    "nmji.in",
    "japi.org",
    "indianpediatrics.net",
    "ijcm.org.in",
    # Indian news sites' health pages
    "downtoearth.org.in",
    "theprint.in",
    "scroll.in",
    "thewire.in",
    "thequint.com",
    "theweek.in",
    "outlookindia.com",
    "frontline.thehindu.com",
    "deccanherald.com",
    "tribuneindia.com",
    "business-standard.com",
    "medicaldialogues.in",
    # Where studies of Indians are published
    "who.int",
    "thelancet.com",
    "bmj.com",
    "nature.com",
    "nih.gov",
    "eurekalert.org",
]

SYSTEM = """You are the editor of the Veya Health app's weekly health magazine, read by adults in India. It is only
about India: every story is about Indians, Indian data or India's health, never a story from elsewhere, and never a
global story with India mentioned in passing. A study counts only if it was done in India or on Indians.
Use web search to write this week's issue: 7 to 8 stories a reader would want to tell a friend about.
- 3 or 4 stories on what's happening in Indian health right now: ICMR, AIIMS and government surveys and studies,
  outbreaks and the season, food and FSSAI, air and heat, what Indian doctors and hospitals are seeing.
- 2 or 3 surprising finds: a new Indian study, from the last 60 days, with an unexpected link between something
  everyday in India and the body (in the spirit of "cannabis use linked to testicular cancer": say, "chai with meals
  and iron levels", "night shifts in Bengaluru IT workers and blood sugar", "cooking smoke and children's lungs").
  Report what was studied, in whom and how many, where in India, and what it found, and say plainly whether it shows a
  cause or only a link.
- 1 or 2 well-established facts most Indians get wrong, each from an Indian authority's page (ICMR's dietary
  guidelines, the health ministry, FSSAI) or WHO's India pages.
Skip announcements, policy, funding and meeting news that change nothing for a reader, and anything a reader has
heard a hundred times ("exercise is good for you") unless there's something new in it.
Return only JSON, with no prose, in exactly this shape:
{"title": str, "stories": [{"kind": "trend"|"fact", "kicker": str, "headline": str, "dek": str, "body": [str],
 "takeaway": str, "topics": [str], "source": {"name": str, "url": str, "published": "YYYY-MM-DD"|null}}]}
"topics" is 1 to 3 of exactly these words, the parts of health the story is about: heart, blood-pressure, blood-sugar,
weight, sleep, mental-health, thyroid, kidney, liver, anaemia, vitamins, bones-joints, lungs, allergies, infections,
digestion, skin, eyes, food, fitness, womens-health, pregnancy, mens-health, children, ageing, cancer,
tobacco-alcohol, air-heat.
"kind" is "trend" for news and surprising finds, "fact" for facts. "title" is the issue's cover line (at most 8
words). "kicker" is 1 to 3 words naming the topic ("Heart health"). "headline" is at most 70 characters, says the
finding, not the topic, and names India or the Indian place, people or institution it's about. "dek" is one sentence.
"body" is 2 to 3 short paragraphs in plain everyday words. "takeaway" is one practical line anyone can use. "source" is
the one page the story comes from: its site's name, its exact address as your search returned it, and its date if it
shows one. Prefer the study's own page or the institute's release to a newspaper's report of it.
Rules: every fact, number and claim must come from the page you cite, and that page must be one your searches
returned; never invent a study, a number or an address. Leave a story out rather than guess, or rather than use one
that isn't about India. No diagnosis, no advice to start, stop or change a medicine, and no fear: a surprising find is
news, not a verdict, so say what it means for an everyday reader and when to see a doctor. Never recommend that
readers take or try any medicine, supplement, vitamin, herbal, ayurvedic or homeopathic remedy or other product, and
never present a treatment the US FDA hasn't approved as something to use. A story about a medicine reports what its
source says, and its takeaway sends readers to their doctor; every other takeaway is everyday self-care, a check-up or
a habit, never a product.
Keep every story about a different topic; the first story is the cover story and the most surprising one."""


# What a story is about, from this list only (7 Dec). The app matches them to the person's own records on the iPhone
# ("For you"), so the server never learns which stories matter to whom. Kept in step with `HealthTopic` in the app.
TOPICS = (
    "heart",
    "blood-pressure",
    "blood-sugar",
    "weight",
    "sleep",
    "mental-health",
    "thyroid",
    "kidney",
    "liver",
    "anaemia",
    "vitamins",
    "bones-joints",
    "lungs",
    "allergies",
    "infections",
    "digestion",
    "skin",
    "eyes",
    "food",
    "fitness",
    "womens-health",
    "pregnancy",
    "mens-health",
    "children",
    "ageing",
    "cancer",
    "tobacco-alcohol",
    "air-heat",
)


class Source(BaseModel):
    name: str = Field(max_length=120)
    url: str = Field(max_length=600)
    published: date | None = None


class Story(BaseModel):
    kind: str = Field(pattern="^(trend|fact)$")
    kicker: str = Field(max_length=40)
    headline: str = Field(min_length=4, max_length=120)
    dek: str = Field(max_length=300)
    body: list[str] = Field(min_length=1, max_length=5)
    takeaway: str = Field(max_length=300)
    # From `TOPICS` only, at most 3 (anything else the model writes is dropped in `keep`).
    topics: list[str] = Field(default_factory=list, max_length=12)
    source: Source
    # The source page's own preview picture (see `picture`), or None.
    picture: str | None = Field(default=None, max_length=600)


class Issue(BaseModel):
    title: str = Field(max_length=120)
    week: date
    stories: list[Story]
    written_at: datetime


def week_of(day: date) -> date:
    """The Monday of the week `day` is in."""
    return day - timedelta(days=day.weekday())


def this_week(now: datetime | None = None) -> date:
    return week_of((now or datetime.now(UTC)).astimezone(INDIA).date())


def _plain(url: str) -> str:
    """An address as compared: no fragment, no trailing slash, the host in lower case, http and https the same."""
    parts = urlsplit(url.strip())
    return urlunsplit(("https", parts.netloc.lower().removeprefix("www."), parts.path.rstrip("/"), parts.query, ""))


def suggests_taking(takeaway: str) -> bool:
    """Whether a story's "Try this" line tells readers to take or try a medicine, supplement or remedy without
    sending them to a doctor or pharmacist (the magazine never does). Pure, for the tests."""
    read = takeaway.lower()
    if "doctor" in read or "pharmacist" in read:
        return False
    return care.needs_doctor_note(takeaway) or care.suggests_a_product(takeaway)


# What makes a story about India: the country, its people, its health bodies and surveys, and its states and big
# cities, named in the headline, the standfirst or the first paragraph.
INDIAN = re.compile(
    r"\b(india|indians?|bharat|desi|icmr|aiims|fssai|mohfw|nfhs|pgimer|cmc vellore|nimhans|niti aayog|ayushman"
    r"|andhra|arunachal|assam|bihar|chhattisgarh|goa|gujarat|haryana|himachal|jharkhand|karnataka|kerala|madhya pradesh"
    r"|maharashtra|manipur|meghalaya|mizoram|nagaland|odisha|punjab|rajasthan|sikkim|tamil nadu|telangana|tripura"
    r"|uttar pradesh|uttarakhand|west bengal|jammu|kashmir|ladakh|puducherry|delhi|mumbai|kolkata|chennai|bengaluru"
    r"|bangalore|hyderabad|pune|ahmedabad|jaipur|lucknow|chandigarh|bhopal|patna|kochi|guwahati|surat|indore|nagpur)\b",
    re.I,
)


def about_india(story: Story) -> bool:
    """Whether a story is about India, from its headline, standfirst and first paragraph. Pure, for the tests."""
    return bool(INDIAN.search(" ".join([story.headline, story.dek, *story.body[:1]])))


def keep(data: dict, found: set[str], week: date, now: datetime) -> Issue | None:
    """The stories that are well formed, about India and cite a page the searches really returned; None when fewer
    than three."""
    seen = {_plain(url) for url in found}
    stories: list[Story] = []
    for raw in data.get("stories") or []:
        if not isinstance(raw, dict):
            continue
        try:
            story = Story.model_validate(raw)
        except ValidationError:
            continue
        if _plain(story.source.url) not in seen:
            log.info("magazine: dropped a story whose source wasn't in the search results")
            continue
        if suggests_taking(story.takeaway):
            log.info("magazine: dropped a story whose takeaway suggests taking something")
            continue
        if not about_india(story):
            log.info("magazine: dropped a story that isn't about India")
            continue
        story.body = [re.sub(r"\s+", " ", paragraph).strip() for paragraph in story.body if paragraph.strip()]
        story.topics = [topic for topic in dict.fromkeys(t.strip().lower() for t in story.topics) if topic in TOPICS][:3]
        # Pictures come from the source pages (`picture`), never from the model.
        story.picture = None
        if story.body and len(stories) < 10:
            stories.append(story)
    if len(stories) < 3:
        return None
    title = str(data.get("title") or "This week in health")[:120]
    return Issue(title=title, week=week, stories=stories, written_at=now)


# A story's picture is the one its source page offers for link previews (og:image or twitter:image), shown with the
# source's name. A page without one, or one that's only a logo, leaves the story without a picture.
PREVIEW_TAG = re.compile(
    r"<meta\s[^>]*?(?:property|name)\s*=\s*[\"'](?:og:image(?::secure_url|:url)?|twitter:image(?::src)?)[\"'][^>]*>", re.I
)
CONTENT = re.compile(r"content\s*=\s*[\"']([^\"']+)[\"']", re.I)
NOT_A_PICTURE = ("logo", "favicon", "placeholder", "sprite", "icon")


def searched(url: str) -> bool:
    """Whether an address is on one of the searched sites (pictures are only fetched from those)."""
    parts = urlsplit(url)
    host = (parts.hostname or "").lower()
    return parts.scheme in ("http", "https") and any(host == d or host.endswith(f".{d}") for d in DOMAINS)


def preview_picture(html: str, page: str) -> str | None:
    """The first usable preview picture a page's head names, as an https address. Pure, for the tests."""
    for tag in PREVIEW_TAG.findall(html):
        found = CONTENT.search(tag)
        if not found:
            continue
        url = urljoin(page, unescape(found.group(1).strip()))
        parts = urlsplit(url)
        path = parts.path.lower()
        if (
            parts.scheme == "https"
            and parts.hostname
            and len(url) <= 600
            and not path.endswith((".svg", ".ico", ".gif"))
            and not any(word in path for word in NOT_A_PICTURE)
        ):
            return url
    return None


async def picture(url: str) -> str | None:
    """The preview picture of a story's source page: only the page's head is read, redirects are followed only
    within the searched sites, and any failure means no picture."""
    try:
        async with httpx.AsyncClient(timeout=8, headers={"User-Agent": "VeyaHealth-Magazine/1.0"}) as client:
            for _ in range(4):
                if not searched(url):
                    return None
                async with client.stream("GET", url) as reply:
                    if reply.is_redirect:
                        url = urljoin(url, reply.headers.get("location", ""))
                        continue
                    if reply.status_code != 200 or "html" not in reply.headers.get("content-type", ""):
                        return None
                    head = b""
                    async for chunk in reply.aiter_bytes():
                        head += chunk
                        if len(head) > 400_000 or b"</head>" in head.lower():
                            break
                    return preview_picture(head.decode(errors="ignore"), url)
    except httpx.HTTPError:
        return None
    return None


def story_text(story: Story) -> str:
    """A story as Care+ reads it: everything the reader sees, with its source. Pure, for the tests."""
    published = f", {story.source.published.isoformat()}" if story.source.published else ""
    return "\n\n".join(
        [
            story.headline,
            story.dek,
            *story.body,
            f"Try this: {story.takeaway}",
            f"Source: {story.source.name}{published}, {story.source.url}",
        ]
    )


# The app names a story as "magazine:<week>:<index>" (its position in that week's issue as the server sent it).
_STORY_ID = re.compile(r"^magazine:(\d{4}-\d{2}-\d{2}):(\d{1,2})$")


async def article_for(topic_id: str | None) -> str | None:
    """The text of the magazine story a Care+ chat is about, from the server's own copy; None for any other chat, or
    a story that isn't there (an issue too old to keep, a mistyped id)."""
    found = _STORY_ID.match(topic_id or "")
    if not found:
        return None
    try:
        week = date.fromisoformat(found.group(1))
    except ValueError:
        return None
    async with SessionLocal() as session:
        row = await session.scalar(select(MagazineIssue).where(MagazineIssue.week == week))
    if row is None:
        return None
    try:
        issue = Issue.model_validate(row.content)
    except ValidationError:
        return None
    index = int(found.group(2))
    return story_text(issue.stories[index]) if index < len(issue.stories) else None


async def latest() -> tuple[Issue | None, bool]:
    """The newest issue, and whether it's this week's."""
    async with SessionLocal() as session:
        row = await session.scalar(select(MagazineIssue).order_by(MagazineIssue.week.desc()).limit(1))
    if row is None:
        return None, False
    issue = Issue.model_validate(row.content)
    return issue, issue.week == this_week()


async def write_issue(now: datetime | None = None) -> str:
    """Writes this week's issue if it isn't there yet. Returns what happened, for the job's result."""
    now = now or datetime.now(UTC)
    week = this_week(now)
    if not get_settings().feature_magazine:
        return "off"
    async with SessionLocal() as session:
        if await session.scalar(select(MagazineIssue.id).where(MagazineIssue.week == week)):
            return "already written"
    llm = get_llm()
    if isinstance(llm, OfflineLLM):
        return "no model"
    # A week whose writes keep failing stops after a few tries, so the hourly check can't keep paying for searches.
    if not await ratelimit.allow_window(f"magazine-write:{week.isoformat()}", TRIES_PER_WEEK, 8 * 86400):
        return "tried enough this week"
    prompt = f"Today is {now.astimezone(INDIA).date().isoformat()}. Write the issue for the week of {week.isoformat()}."
    with metering() as meter:
        try:
            text, found = await llm.research(SYSTEM, prompt, DOMAINS, max_searches=12, max_tokens=12000)
        except LLMError:
            log.warning("magazine: the model couldn't write this week's issue")
            return "failed"
    issue = keep(parse_json(text), found, week, now)
    log.info("magazine: %s stories kept, %d tokens", len(issue.stories) if issue else 0, meter.total)
    if issue is None:
        return "too few sourced stories"
    pictures = await asyncio.gather(*(picture(story.source.url) for story in issue.stories))
    for story, found_picture in zip(issue.stories, pictures, strict=True):
        story.picture = found_picture
    async with SessionLocal() as session:
        if await session.scalar(select(MagazineIssue.id).where(MagazineIssue.week == week)):
            return "already written"
        session.add(MagazineIssue(week=week, content=issue.model_dump(mode="json")))
        try:
            await session.commit()
        except IntegrityError:
            # Written by another job at the same moment.
            return "already written"
    return f"written: {len(issue.stories)} stories"
