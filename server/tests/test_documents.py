import asyncio
import io
import uuid
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

import pytest
from httpx import AsyncClient
from PIL import Image, ImageDraw, ImageFont
from sqlalchemy import update
from sqlalchemy.ext.asyncio import AsyncSession

from app import worker
from app.api.routes import documents as documents_route
from app.config import get_settings
from app.db import SessionLocal
from app.models import Document
from app.schemas.documents import Extracted, LabFinding, LabResult
from app.services import jobs, storage, usage
from app.services.documents import extract as extract_module
from app.services.documents import ocr as ocr_module
from app.services.documents import pipeline
from app.services.documents.extract import _canonical, _date, by_rules, merge, plain_frequency
from app.services.documents.text import chunks, clean_pages
from tests.conftest import bearer, pushes, sign_in

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"

LAB_TEXT = """City Diagnostics Lab
Lipid Profile and HbA1c
Date: 12/08/2026
Test            Result   Unit    Range
HbA1c           6.4      %       4.0 - 5.6
LDL Cholesterol 134      mg/dL   < 100
HDL Cholesterol 48       mg/dL   > 40
Haemoglobin     13.1     g/dL    12.0 - 15.5
"""


def lab_image() -> bytes:
    font = ImageFont.truetype(FONT, 34) if Path(FONT).exists() else ImageFont.load_default()
    image = Image.new("RGB", (1400, 520), "white")
    draw = ImageDraw.Draw(image)
    for index, line in enumerate(LAB_TEXT.splitlines()):
        draw.text((40, 30 + index * 52), line, fill="black", font=font)
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


def test_rules_read_lab_results() -> None:
    extracted = by_rules(LAB_TEXT, "lab_report")
    found = {r.test: r for r in extracted.results}
    assert found["HbA1c"].value == 6.4 and found["HbA1c"].high == 5.6 and found["HbA1c"].low == 4.0
    assert found["LDL Cholesterol"].high == 100 and found["LDL Cholesterol"].low is None
    assert found["HDL Cholesterol"].low == 40
    assert extracted.date is not None and extracted.date.isoformat() == "2026-08-12"
    assert extracted.category in {"diabetes", "heart"}


def test_rules_read_prescriptions() -> None:
    text = "Dr. Meera Iyer\n1. Tab Metformin 500 mg 1-0-1 after food x 30 days\n2. Atorvastatin 10mg at night\n"
    items = by_rules(text, "prescription").items
    assert [(i.name, i.strength) for i in items] == [("Metformin", "500mg"), ("Atorvastatin", "10mg")]
    assert items[0].duration_days == 30 and items[0].frequency == "1-0-1"


async def test_upload_reads_a_lab_report(client: AsyncClient, user: dict) -> None:
    data = lab_image()
    response = await client.post(
        "/v1/documents",
        headers=bearer(user),
        data={"kind": "lab_report", "client_id": "doc-1"},
        files={"file": ("report.png", data, "image/png")},
    )
    assert response.status_code == 202, response.text
    document = (await client.get(f"/v1/documents/{response.json()['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready", document
    tests = {r["test"].lower() for r in document["extracted"]["results"]}
    assert any("hba1c" in t for t in tests)
    # The file comes back as it went in, but is encrypted on disk.
    file = await client.get(f"/v1/documents/{document['id']}/file", headers=bearer(user))
    assert file.content == data
    user_id = (await client.get("/v1/me", headers=bearer(user))).json()["id"]
    kept = await storage.stored(storage.new_key(uuid.UUID(user_id), uuid.UUID(document["id"])))
    assert kept != data and b"PNG" not in kept[:16]


async def test_the_list_can_be_brief_and_paged(client: AsyncClient, user: dict) -> None:
    sent = []
    for name in ("a", "b", "c"):
        reply = await client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": f"doc-{name}"},
            files={"file": (f"{name}.png", lab_image(), "image/png")},
        )
        assert reply.status_code == 202, reply.text
        sent.append(reply.json()["id"])
    everything = (await client.get("/v1/documents", headers=bearer(user))).json()
    assert [row["id"] for row in everything] == sent[::-1] and all(row["extracted"] for row in everything)
    # Brief: the same rows with what the app needs to find a page, and no reading.
    brief = (await client.get("/v1/documents", params={"brief": "true"}, headers=bearer(user))).json()
    assert [(row["id"], row["client_id"]) for row in brief] == [(row["id"], row["client_id"]) for row in everything]
    assert all(row["extracted"] is None and row["status"] == "ready" for row in brief)
    # Paged: two, then the rest from where the first page ended.
    first = (await client.get("/v1/documents", params={"brief": "true", "limit": 2}, headers=bearer(user))).json()
    assert [row["id"] for row in first] == sent[::-1][:2]
    rest = (await client.get("/v1/documents", params={"limit": 2, "before": first[-1]["created_at"]}, headers=bearer(user))).json()
    assert [row["id"] for row in rest] == sent[:1] and rest[0]["extracted"]
    assert (await client.get("/v1/documents", params={"limit": 0}, headers=bearer(user))).status_code == 422


def test_rules_keep_a_repeat_in_another_unit_and_name_a_different_value() -> None:
    text = (
        "Neutrophils 55 % 40 - 80\nNeutrophils 4.4 10^3/uL 2.0 - 7.0\n"
        "Glucose 92 mg/dL 70 - 100\nGlucose 148 mg/dL 70 - 140\n"
        "Triglycerides 162.5 mg/dL < 150\nTriglycerides 162 mg/dL < 150\n"
    )
    extracted = by_rules(text, "lab_report")
    # Another unit is its own result; the same unit again keeps the first.
    assert [(r.test, r.value) for r in extracted.results] == [
        ("Neutrophils", 55),
        ("Neutrophils", 4.4),
        ("Glucose", 92),
        ("Triglycerides", 162.5),
    ]
    # A really different second value is named, a rounded copy isn't.
    assert [note for note in extracted.notes if "more than once" in note] == [
        "Glucose is printed more than once with different values: the first was kept. Check against the report."
    ]


def test_a_garbled_text_layer_isnt_trusted() -> None:
    assert ocr_module.usable("HbA1c 6.4 % 4.0 - 5.6 Fasting Glucose 92 mg/dL 70 - 100")
    assert ocr_module.usable("हीमोग्लोबिन 13.5 ग्राम प्रति डेसीलीटर सामान्य सीमा 13 से 17")
    assert not ocr_module.usable("(cid:12)(cid:44)(cid:7)(cid:19)(cid:3)(cid:88)(cid:21)(cid:9) (cid:30)(cid:31)")
    assert not ocr_module.usable("□□□ ▯▯▯ ··· ••• ◦◦◦ ▪▪▪ ––– ___ === +++ ~~~ ^^^ ### @@@")
    assert not ocr_module.usable("HbA1c 6.4")


async def test_one_page_that_wont_open_doesnt_lose_the_rest(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    later(monkeypatch)
    real = pipeline.read_text
    opened: list[int] = []

    def read(data, content_type, left, layer=None):  # type: ignore[no-untyped-def]
        opened.append(len(opened))
        if len(opened) == 2:
            raise OSError("damaged file")
        return real(data, content_type, left, layer)

    monkeypatch.setattr(pipeline, "read_text", read)
    group = str(uuid.uuid4())
    first = await send_page(client, user, group, 0, 2, text_image(PAGE_ONE))
    await send_page(client, user, group, 1, 2, text_image(PAGE_TWO))
    document = (await client.get(f"/v1/documents/{first['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready", document
    assert any("hba1c" in r["test"].lower() for r in document["extracted"]["results"])
    assert "Page 2 couldn't be opened and was left out." in document["extracted"]["notes"]


async def test_a_reading_that_runs_out_of_time_says_so(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    queued: list = []

    async def hold(document_id, defer_by=None):  # type: ignore[no-untyped-def]
        queued.append(document_id)

    monkeypatch.setattr(jobs, "enqueue_document", hold)
    sent = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
    )
    assert sent.status_code == 202 and sent.json()["status"] == "processing" and queued

    async def slow(session, document, pages):  # type: ignore[no-untyped-def]
        await asyncio.sleep(30)

    monkeypatch.setattr(pipeline, "_read", slow)
    # The worker's job timeout, as it reaches the reading: a cancel, after "long enough" (here: at once).
    monkeypatch.setattr(pipeline, "TIMED_OUT_AFTER", 0.0)
    reading = asyncio.create_task(pipeline.process_document(queued[0]))
    await asyncio.sleep(0.3)
    reading.cancel()
    with pytest.raises(asyncio.CancelledError):
        await reading
    document = (await client.get(f"/v1/documents/{sent.json()['id']}", headers=bearer(user))).json()
    assert (document["status"], document["error"]) == ("failed", pipeline.TOO_LONG)


async def test_a_file_that_cant_be_deleted_isnt_an_error(monkeypatch: pytest.MonkeyPatch) -> None:
    def broken(key):  # type: ignore[no-untyped-def]
        raise PermissionError("read-only volume")

    monkeypatch.setattr(storage, "_path", broken)
    assert await storage.delete("someone/some-file") is None


async def test_documents_are_private_and_deletable(client: AsyncClient, user: dict) -> None:
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    other = await sign_in(client, "someone@example.com")
    assert (await client.get(f"/v1/documents/{created['id']}", headers=bearer(other))).status_code == 404
    assert (await client.get("/v1/documents", headers=bearer(other))).json() == []
    assert (await client.delete(f"/v1/documents/{created['id']}", headers=bearer(user))).status_code == 204
    assert (await client.get(f"/v1/documents/{created['id']}", headers=bearer(user))).status_code == 404


async def test_upload_checks(client: AsyncClient, user: dict) -> None:
    wrong_type = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("a.txt", b"hello", "text/plain")}
    )
    assert wrong_type.status_code == 415
    wrong_kind = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "selfie"}, files={"file": ("a.png", b"x", "image/png")}
    )
    assert wrong_kind.status_code == 422
    # The type comes from the bytes, not from what the app says: text called a PNG is refused...
    pretend = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("a.png", b"not an image", "image/png")}
    )
    assert pretend.status_code == 415
    # ...and a real PNG sent as anything is a PNG.
    unlabelled = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("a", lab_image(), "application/octet-stream")}
    )
    assert unlabelled.status_code == 202 and unlabelled.json()["content_type"] == "image/png"
    # A PNG that's broken inside is kept, and fails to read with a message.
    broken = await client.post(
        "/v1/documents",
        headers=bearer(user),
        data={"kind": "lab_report"},
        files={"file": ("b.png", b"\x89PNG\r\n\x1a\n" + b"x" * 40, "image/png")},
    )
    assert broken.status_code == 202
    document = (await client.get(f"/v1/documents/{broken.json()['id']}", headers=bearer(user))).json()
    assert document["status"] == "failed" and document["error"]


def test_scan_errors_in_test_names_are_fixed() -> None:
    text = "HbAlIc 6.4 % 4.0-5.6\nVitamin Bl2 180 pg/mL 200 - 900\nSomething Rare 3 U 1 - 5\n"
    names = [r.test for r in by_rules(text, "lab_report").results]
    assert names == ["HbA1c", "Vitamin B12", "Something Rare"]


def test_test_names_are_not_matched_loosely() -> None:
    # Other tests that look alike stay themselves: never filed under LDL, HDL, T4 or B12.
    for name in ["VLDL Cholesterol", "Non-HDL Cholesterol", "Free T5", "Vitamin B6", "Total T4", "Urea Nitrogen"]:
        assert _canonical(name) == name
    # One letter misread (and only one known test that close) is fixed; digits never are.
    assert _canonical("Ferritim") == "Ferritin"
    assert _canonical("Free T3") == "Free T3" and _canonical("Free T4") == "Free T4"
    assert _canonical("HDL CHOLESTEROL") == "HDL Cholesterol"


def test_report_dates() -> None:
    today = date(2026, 12, 5)
    # India first: day/month. US-style when only month/day makes sense.
    assert _date("Date: 12/08/2026", today) == date(2026, 8, 12)
    assert _date("Date: 08/25/2026", today) == date(2026, 8, 25)
    assert _date("Reported 2026-03-04", today) == date(2026, 3, 4)
    assert _date("Collected on Aug 25, 2026", today) == date(2026, 8, 25)
    assert _date("Report date: 3rd March 2026", today) == date(2026, 3, 3)
    # A date of birth or a follow-up is never the report's date; the one named as the report's wins.
    assert _date("DOB: 01/02/1980  Age 46\nPrinted 01/12/2026\nReported: 28/11/2026", today) == date(2026, 11, 28)
    assert _date("Age/Sex: 45 Y / M   Date: 12/08/2026", today) == date(2026, 8, 12)
    assert _date("Next visit 01/01/2027", today) is None
    # Nothing in the future.
    assert _date("Date: 12/08/2031", today) is None


# --- Pages read together, repeats, cost and the stuck-document sweep


def text_image(text: str) -> bytes:
    font = ImageFont.truetype(FONT, 34) if Path(FONT).exists() else ImageFont.load_default()
    lines = text.splitlines()
    image = Image.new("RGB", (1400, 60 + 52 * len(lines)), "white")
    draw = ImageDraw.Draw(image)
    for index, line in enumerate(lines):
        draw.text((40, 30 + index * 52), line, fill="black", font=font)
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


PAGE_ONE = "City Diagnostics Lab\nDate: 12/08/2026\nHbA1c           6.4      %       4.0 - 5.6\n"
PAGE_TWO = "Page 2\nLDL Cholesterol 134      mg/dL   < 100\n"


def later(monkeypatch: pytest.MonkeyPatch) -> list:
    """The waits for a document's other pages, recorded instead of queued."""
    waits: list = []

    async def wait(document_id):  # type: ignore[no-untyped-def]
        waits.append(document_id)

    monkeypatch.setattr(documents_route, "read_later", wait)
    return waits


async def send_page(client: AsyncClient, user: dict, group: str, page: int, count: int, data: bytes, **extra: str) -> dict:
    response = await client.post(
        "/v1/documents",
        headers=bearer(user),
        data={"kind": "lab_report", "client_id": f"{group}-{page}", "group": group, "page": str(page), "page_count": str(count), **extra},
        files={"file": (f"page-{page}.png", data, "image/png")},
    )
    assert response.status_code == 202, response.text
    return response.json()


async def test_pages_are_read_together_once_all_arrive(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    waits = later(monkeypatch)
    group = str(uuid.uuid4()).upper()
    first = await send_page(client, user, group, 0, 2, text_image(PAGE_ONE))
    # Kept, waiting for page 2 (and read anyway once the wait is over).
    assert first["status"] == "processing" and waits == [uuid.UUID(first["id"])]
    second = await send_page(client, user, group, 1, 2, text_image(PAGE_TWO))
    assert second["status"] == "stored" and second["extracted"] is None
    document = (await client.get(f"/v1/documents/{first['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready", document
    tests = {r["test"] for r in document["extracted"]["results"]}
    # One reading over both pages: page 2's value is on the same document.
    assert "HbA1c" in tests and "LDL Cholesterol" in tests
    assert document["pages"] == 2 and document["extracted"]["notes"] == []
    assert len(pushes) == 1
    # The wait ending afterwards finds it read and does nothing.
    assert await pipeline.process_document(uuid.UUID(first["id"])) == "ready"
    assert len(pushes) == 1


async def test_a_missing_page_doesnt_hold_up_the_rest(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    later(monkeypatch)
    group = str(uuid.uuid4())
    first = await send_page(client, user, group, 0, 3, text_image(PAGE_ONE))
    # The wait is over: what arrived is read, and the result says what wasn't.
    assert await pipeline.process_document(uuid.UUID(first["id"])) == "ready"
    document = (await client.get(f"/v1/documents/{first['id']}", headers=bearer(user))).json()
    assert document["extracted"]["notes"] == ["Read 1 of 3 pages: the others hadn't arrived."]


PAGE_THREE = "Page 3\nUric Acid       5.5      mg/dL   3.4 - 7.0\n"


async def read_alone(client: AsyncClient, user: dict, group: str, count: int) -> uuid.UUID:
    """Page 1 of `count`, read once the wait for the others is over, with only itself."""
    first = await send_page(client, user, group, 0, count, text_image(PAGE_ONE))
    document_id = uuid.UUID(first["id"])
    assert await pipeline.process_document(document_id) == "ready"
    return document_id


async def fetched(client: AsyncClient, user: dict, document_id: uuid.UUID) -> dict:
    return (await client.get(f"/v1/documents/{document_id}", headers=bearer(user))).json()


async def test_late_pages_are_read_again_once_the_set_is_complete(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    later(monkeypatch)
    group = str(uuid.uuid4())
    document_id = await read_alone(client, user, group, 3)
    # A straggler that leaves the set incomplete: not read yet.
    await send_page(client, user, group, 1, 3, text_image(PAGE_TWO))
    assert (await fetched(client, user, document_id))["pages"] == 1
    # The last one: a single reading of all three.
    await send_page(client, user, group, 2, 3, text_image(PAGE_THREE))
    document = await fetched(client, user, document_id)
    assert document["status"] == "ready" and document["pages"] == 3
    assert {"LDL Cholesterol", "Uric Acid"} <= {r["test"] for r in document["extracted"]["results"]}
    async with SessionLocal() as session:
        assert (await session.get(Document, document_id)).rereads == 1


async def test_late_pages_that_stop_coming_are_read_once_it_goes_quiet(
    client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch
) -> None:
    later(monkeypatch)
    group = str(uuid.uuid4())
    document_id = await read_alone(client, user, group, 3)
    await send_page(client, user, group, 1, 3, text_image(PAGE_TWO))
    # Too soon after the last page: left alone.
    assert await pipeline.reread_quiet() == 0
    # Quiet for ten minutes: read with what's there.
    assert await pipeline.reread_quiet(datetime.now(UTC) + timedelta(minutes=11)) == 1
    assert (await fetched(client, user, document_id))["pages"] == 2
    # Nothing new since: not read again.
    assert await pipeline.reread_quiet(datetime.now(UTC) + timedelta(minutes=22)) == 0


async def test_late_pages_past_the_limit_or_the_cap_are_noted_not_read(
    client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch
) -> None:
    later(monkeypatch)
    # Read again twice already.
    group = str(uuid.uuid4())
    document_id = await read_alone(client, user, group, 2)
    async with SessionLocal() as session:
        await session.execute(update(Document).where(Document.id == document_id).values(rereads=pipeline.MAX_REREADS))
        await session.commit()
    await send_page(client, user, group, 1, 2, text_image(PAGE_TWO))
    document = await fetched(client, user, document_id)
    assert document["status"] == "ready" and document["pages"] == 1
    assert pipeline.LATE_UNREAD in document["extracted"]["notes"]
    # Past today's cap: the earlier reading stays, and nothing is read.
    group = str(uuid.uuid4())
    document_id = await read_alone(client, user, group, 2)
    monkeypatch.setattr(get_settings(), "care_daily_tokens", 0)
    await send_page(client, user, group, 1, 2, text_image(PAGE_TWO))
    document = await fetched(client, user, document_id)
    assert document["status"] == "ready" and document["pages"] == 1
    assert pipeline.LATE_OVER_CAP in document["extracted"]["notes"]


async def test_pages_the_phone_read_are_only_kept(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    waits = later(monkeypatch)
    group = str(uuid.uuid4())
    first = await send_page(client, user, group, 0, 1, text_image(PAGE_ONE), read="false")
    assert first["status"] == "stored" and waits == []
    # Read later on request.
    retried = await client.post(f"/v1/documents/{first['id']}/retry", headers=bearer(user))
    assert retried.status_code == 202 and retried.json()["status"] == "ready"


async def test_older_apps_pages(client: AsyncClient, user: dict) -> None:
    group = str(uuid.uuid4()).upper()
    sent = []
    for page, text in enumerate([PAGE_ONE, PAGE_TWO]):
        response = await client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": f"{group}-{page}"},
            files={"file": ("p.png", text_image(text), "image/png")},
        )
        assert response.status_code == 202
        sent.append(response.json())
    # Page one is read as before; page two is kept, never read on its own.
    assert sent[0]["status"] == "ready" and sent[0]["group_id"] == group
    assert sent[1]["status"] == "stored" and sent[1]["page_index"] == 1
    assert len(pushes) == 1


async def test_a_repeated_upload_returns_the_first(client: AsyncClient, user: dict) -> None:
    def send() -> object:
        return client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": "same-page"},
            files={"file": ("r.png", lab_image(), "image/png")},
        )

    first = await send()
    again = await send()
    assert first.status_code == 202 and again.status_code == 200
    assert again.json()["id"] == first.json()["id"]
    assert len((await client.get("/v1/documents", headers=bearer(user))).json()) == 1
    # With an Idempotency-Key too, as the app sends.
    keyed = await client.post(
        "/v1/documents",
        headers={**bearer(user), "Idempotency-Key": "k-1"},
        data={"kind": "lab_report", "client_id": "same-page"},
        files={"file": ("r.png", lab_image(), "image/png")},
    )
    assert keyed.json()["id"] == first.json()["id"]


async def test_the_same_file_twice_is_flagged_not_read_again(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    data = lab_image()
    first = (
        await client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": "a"},
            files={"file": ("r.png", data, "image/png")},
        )
    ).json()
    reads = []
    original = ocr_module.read_text

    def counted(*args):  # type: ignore[no-untyped-def]
        reads.append(1)
        return original(*args)

    monkeypatch.setattr(pipeline, "read_text", counted)
    second = (
        await client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": "b"},
            files={"file": ("r.png", data, "image/png")},
        )
    ).json()
    document = (await client.get(f"/v1/documents/{second['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready" and document["extracted"]["duplicate_of"] == "a"
    assert reads == [] and first["id"] != second["id"]


async def test_retry_while_reading_is_refused(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    queued = []

    async def queue(document_id):  # type: ignore[no-untyped-def]
        queued.append(document_id)

    monkeypatch.setattr(jobs, "enqueue_document", queue)
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    assert created["status"] == "processing" and len(queued) == 1
    assert (await client.post(f"/v1/documents/{created['id']}/retry", headers=bearer(user))).status_code == 409
    assert len(queued) == 1


async def test_documents_are_read_from_their_own_queue(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    """A burst of scans waits on the documents queue, one per CPU, never in front of pushes or the cleanup."""
    queue = jobs._enqueue
    monkeypatch.setattr(jobs, "enqueue_document", lambda document_id, defer_by=None: queue("process_document_job", str(document_id)))
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    redis = await jobs.pool()
    assert await redis.zcard(jobs.DOCUMENTS_QUEUE) == 1 and await redis.zcard(jobs.QUEUES["default"]) == 0

    reader = worker.documents_worker()
    assert reader.queue_name == jobs.DOCUMENTS_QUEUE and reader.max_jobs == worker.document_jobs() >= 1
    reader.burst = True
    await reader.async_run()
    await reader.close()
    assert (await client.get(f"/v1/documents/{created['id']}", headers=bearer(user))).json()["status"] == "ready"


def test_one_document_at_a_time_per_cpu(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    quota = tmp_path / "cpu.max"
    quota.write_text("150000 100000\n")
    assert worker.cpus(str(quota)) == 1
    quota.write_text("400000 100000\n")
    assert worker.cpus(str(quota)) == 4
    quota.write_text("max 100000\n")
    assert worker.cpus(str(quota)) >= 1
    assert worker.cpus(str(tmp_path / "missing")) >= 1
    monkeypatch.setattr(worker, "cpus", lambda: 32)
    assert worker.document_jobs() == worker.AUTO_DOCUMENT_JOBS_MAX
    monkeypatch.setattr(get_settings(), "document_jobs", 6)
    assert worker.document_jobs() == 6


async def test_upload_survives_redis_being_down_and_the_sweep_reads_it(
    client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch
) -> None:
    async def down(document_id):  # type: ignore[no-untyped-def]
        raise jobs.QueueUnavailable

    monkeypatch.setattr(jobs, "enqueue_document", down)
    created = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
    )
    assert created.status_code == 202 and created.json()["status"] == "processing"
    # Too soon: left alone.
    assert await pipeline.sweep_stuck() == {"requeued": 0, "failed": 0}

    async def inline(document_id):  # type: ignore[no-untyped-def]
        await pipeline.process_document(document_id)

    monkeypatch.setattr(jobs, "enqueue_document", inline)
    assert await pipeline.sweep_stuck(datetime.now(UTC) + timedelta(minutes=11)) == {"requeued": 1, "failed": 0}
    document = (await client.get(f"/v1/documents/{created.json()['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready"


async def test_the_sweep_gives_up_after_a_few_tries(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    async def nothing(document_id):  # type: ignore[no-untyped-def]
        return None

    monkeypatch.setattr(jobs, "enqueue_document", nothing)
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    async with SessionLocal() as session:
        await session.execute(update(Document).where(Document.id == uuid.UUID(created["id"])).values(attempts=3))
        await session.commit()
    assert await pipeline.sweep_stuck(datetime.now(UTC) + timedelta(minutes=11)) == {"requeued": 0, "failed": 1}
    document = (await client.get(f"/v1/documents/{created['id']}", headers=bearer(user))).json()
    assert document["status"] == "failed" and document["error"]


async def test_a_failed_database_write_leaves_no_file(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    saved: list[str] = []
    original_save = storage.save

    async def save(key, data):  # type: ignore[no-untyped-def]
        saved.append(key)
        await original_save(key, data)

    async def broken(self):  # type: ignore[no-untyped-def]
        raise RuntimeError("database went away")

    monkeypatch.setattr(storage, "save", save)
    monkeypatch.setattr(AsyncSession, "commit", broken)
    try:
        response = await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
        assert response.status_code == 500
    except Exception:  # noqa: S110 (the error may reach the test client as it is)
        pass
    monkeypatch.undo()
    assert len(saved) == 1
    with pytest.raises(Exception):  # noqa: B017
        await storage.stored(saved[0])


async def test_uploads_are_limited_per_hour(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(get_settings(), "document_pages_per_hour", 2)
    codes = []
    for index in range(3):
        response = await client.post(
            "/v1/documents",
            headers=bearer(user),
            data={"kind": "lab_report", "client_id": f"p{index}"},
            files={"file": ("r.png", lab_image(), "image/png")},
        )
        codes.append(response.status_code)
    assert codes == [202, 202, 429]
    # A repeat of a page already sent isn't counted, and still answers.
    again = await client.post(
        "/v1/documents",
        headers=bearer(user),
        data={"kind": "lab_report", "client_id": "p0"},
        files={"file": ("r.png", lab_image(), "image/png")},
    )
    assert again.status_code == 200


async def test_past_the_daily_cap_documents_are_read_by_rules(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    asked: list[bool] = []
    original = pipeline.read_lab

    async def read_lab(pages, use_model=True):  # type: ignore[no-untyped-def]
        asked.append(use_model)
        return await original(pages, use_model=use_model)

    async def over(session, user_id):  # type: ignore[no-untyped-def]
        return True

    monkeypatch.setattr(pipeline, "read_lab", read_lab)
    monkeypatch.setattr(usage, "over_cap", over)
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    document = (await client.get(f"/v1/documents/{created['id']}", headers=bearer(user))).json()
    # Read, not refused: by rules.
    assert asked == [False] and document["status"] == "ready" and document["extracted"]["method"] == "rules"


async def test_a_long_report_is_read_whole_in_parts(monkeypatch: pytest.MonkeyPatch) -> None:
    sent: list[str] = []

    class Model:
        name = "fake"

        async def complete(self, system, messages, max_tokens=2000):  # type: ignore[no-untyped-def]
            sent.append(messages[0].text)
            number = len(sent)
            return (
                '{"title": "Checkup", "date": "2031-01-01", "category": "heart", "results": ['
                f'{{"test": "HbAlc", "value": 6.4, "unit": "%"}}, {{"test": "Test {number}", "value": {number}, "unit": "U"}},'
                '{"test": "Odd", "value": "<0.01"}]}'
            )

    monkeypatch.setattr(extract_module, "get_llm", lambda: Model())
    # 30 pages of different results: far past what one call takes.
    pages = [f"Reported: 12/08/2026\nPage {n} " + "\n".join(f"Result {n}-{i} {i}.5 mg/dL 1 - 9" for i in range(60)) for n in range(30)]
    extracted = await extract_module.read_lab(pages)
    assert len(sent) > 1 and all(len(text) <= extract_module.MODEL_TEXT_LIMIT + 40 for text in sent)
    assert sent[0].startswith(f"Part 1 of {len(sent)}") and "[Page 30]" in sent[-1]
    # Every part's results, the same test once, and a row that isn't a number left out (the rest kept).
    names = [r.test for r in extracted.results]
    assert names.count("HbA1c") == 1 and len(names) == 1 + len(sent)
    # A date in the future is the model's mistake: the rules' pick instead. Nothing was cut, so nothing to say.
    assert extracted.method == "model" and extracted.date == date(2026, 8, 12) and extracted.notes == []
    # Past the cap, the model isn't asked at all.
    assert (await extract_module.read_lab(pages, use_model=False)).method == "rules"


async def test_a_part_the_model_cant_read_is_read_by_rules(monkeypatch: pytest.MonkeyPatch) -> None:
    calls: list[int] = []

    class Model:
        name = "fake"

        async def complete(self, system, messages, max_tokens=2000):  # type: ignore[no-untyped-def]
            calls.append(1)
            if len(calls) == 2:
                raise extract_module.LLMError("down")
            return '{"results": [{"test": "Hemoglobin", "value": 16.5, "unit": "g/dL", "low": 13, "high": 17}]}'

    monkeypatch.setattr(extract_module, "get_llm", lambda: Model())
    pages = ["Hemoglobin 16.5 g/dL 13.0 - 17.0\n" + "x\n" * 4000, "Uric Acid 5.5 mg/dL 3.4 - 7.0\n" + "y\n" * 4000]
    extracted = await extract_module.read_lab(pages)
    assert {r.test for r in extracted.results} == {"Hemoglobin", "Uric Acid"}
    assert extracted.notes == ["Part of this report was read by simpler rules: check its values against the report."]


def test_repeated_page_furniture_and_prose_are_left_out() -> None:
    header = "Patient NAME : Mr A Person\nSample Collected : Apr 08, 2025, 12:00 PM Report Date : Apr 08, 2025, 03:32 PM."
    prose = "Lipid level assessments must be made following 9 to 12 hours of fasting, otherwise assay results might be off."
    pages = [
        f"{header}\nHemoglobin 16.5 g/dL 13.0 - 17.0\nCalculated",
        f"{header}\nMCV 85.9 fl 83 - 101\nCalculated\n{prose}",
        f"{header}\nUric Acid 5.5 mg/dL 3.4 - 7.0\nCalculated",
    ]
    cleaned = clean_pages(pages)
    # The patient block (and its dated line, however long) is kept once, on the first page; prose isn't kept.
    assert cleaned[0].startswith("Patient NAME") and "Report Date" in cleaned[0]
    assert "Patient NAME" not in cleaned[1] and "Patient NAME" not in cleaned[2] and "assessments" not in cleaned[1]
    assert "MCV 85.9" in cleaned[1] and "Uric Acid 5.5" in cleaned[2]
    # A result with a long reference range is a result, not prose.
    row = "LDL Cholesterol 142 mg/dL Optimal: <100 Near Optimal: 100-129 Borderline High: 130-159 High: 160-189 Very High: >=190"
    assert clean_pages([row])[0] == row
    # A prescription keeps its sentences.
    assert prose in clean_pages([prose], prose=False)[0]
    # Parts break between pages, each page marked.
    parts = chunks(["a" * 50, "", "b" * 50], limit=70)
    assert parts == ["[Page 1]\n" + "a" * 50, "[Page 3]\n" + "b" * 50]


def test_results_printed_twice_are_kept_once() -> None:
    summary = Extracted(title="Health Summary", results=[LabResult(test="Triglycerides", value=162.5)])
    table = Extracted(
        issuer="Redcliffe Labs",
        category="heart",
        results=[
            LabResult(test="Triglycerides", value=162.5, unit="mg/dL", high=150),
            LabResult(test="Neutrophils", value=55, unit="%", low=40, high=80),
            LabResult(test="Neutrophils.", value=4.4, unit="10^3/µl", low=2, high=7),
        ],
        findings=[LabFinding(test="HBsAg", result="Non reactive", expected="Non reactive")],
    )
    advisory = Extracted(
        results=[LabResult(test="Triglycerides", value=162, unit="mg/dL")], findings=[LabFinding(test="HBsAg", result="Non reactive")]
    )
    merged = merge([summary, table, advisory])
    triglycerides = merged.results[0]
    assert (triglycerides.unit, triglycerides.high, triglycerides.value) == ("mg/dL", 150, 162.5)
    # The same test in another unit is its own result; the advisory's rounded copy isn't.
    assert [r.test for r in merged.results] == ["Triglycerides", "Neutrophils", "Neutrophils."]
    assert len(merged.findings) == 1 and merged.category == "heart" and merged.issuer == "Redcliffe Labs"


def test_rules_read_results_in_words_and_names_on_their_own_line() -> None:
    text = (
        "HEPATITIS B SURFACE ANTIGEN (HBsAg) NON REACTIVE NON REACTIVE\nImmunochromatographic\n"
        "Urine Glucose (sugar) Negative - Negative\nRed blood Cells Absent /hpf Absent\n"
        "Hemoglobin\nCyanide free spectrophotometry\n16.5 g/dL 13.0 - 17.0\n"
        "SGPT/ALT 42.2 U/L up to 41\nGlucose Fasting 77.7 mg/dL 70 - <100\n"
    )
    extracted = by_rules(text, "lab_report")
    found = {r.test: r for r in extracted.results}
    assert found["Hemoglobin"].value == 16.5 and found["Hemoglobin"].high == 17
    assert found["SGPT/ALT"].high == 41 and found["SGPT/ALT"].low is None
    assert (found["Glucose Fasting"].low, found["Glucose Fasting"].high) == (70, 100)
    findings = {f.test: f for f in extracted.findings}
    assert findings["HEPATITIS B SURFACE ANTIGEN (HBsAg)"].result == "Non reactive"
    assert findings["Urine Glucose (sugar)"].expected == "Negative" and findings["Red blood Cells"].result == "Absent"
    assert _date("Collected : 22/Feb/2026 07:09AM", date(2026, 12, 5)) == date(2026, 2, 22)


def test_shorthand_is_said_plainly() -> None:
    assert plain_frequency("BD") == "twice a day (BD)"
    assert plain_frequency("1-0-1") == "morning and night (1-0-1)"
    assert plain_frequency("1-1-1") == "morning, afternoon and night (1-1-1)"
    assert plain_frequency("½-0-½") == "½ morning, ½ night (½-0-½)"
    assert plain_frequency("OD HS") == "once a day, at bedtime (OD HS)"
    assert plain_frequency("after food") == "after food" and plain_frequency(None) is None


async def test_prescriptions_are_read_from_their_pictures(monkeypatch: pytest.MonkeyPatch) -> None:
    seen: dict = {}

    class Model:
        name = "fake"

        async def see_pages(self, system, prompt, pages, max_tokens=2000):  # type: ignore[no-untyped-def]
            seen.update(pages=len(pages), prompt=prompt, system=system)
            return (
                '{"title": "Fever", "date": "2026-11-30", "category": "infection", "items": ['
                '{"name": "Azithromycin", "strength": "500 mg", "frequency": "OD", "duration_days": 3, "unsure": false, "unclear": "x"},'
                '{"name": "Pan", "frequency": "1-0-1", "unsure": true, "unclear": "the strength"}]}'
            )

        async def complete(self, system, messages, max_tokens=2000):  # type: ignore[no-untyped-def]
            raise AssertionError("read from the pictures, not the text")

    monkeypatch.setattr(extract_module, "get_llm", lambda: Model())
    page = (lab_image(), "image/png")
    extracted = await extract_module.read_prescription([page] * 8, "Dr Rao Clinic")
    # At most six pages, the OCR text beside them, the JSON shape spelled out.
    assert seen["pages"] == 6 and "Dr Rao Clinic" in seen["prompt"] and '"unsure"' in seen["system"] and "{{" not in seen["system"]
    assert extracted.method == "vision" and extracted.date == date(2026, 11, 30)
    first, second = extracted.items
    assert first.frequency == "once a day (OD)" and not first.unsure and first.unclear is None
    assert second.unsure and second.unclear == "the strength"

    # When the model can't look, the text is read (by rules here), shorthand still said plainly.
    class Down(Model):
        async def see_pages(self, system, prompt, pages, max_tokens=2000):  # type: ignore[no-untyped-def]
            raise extract_module.LLMError("down")

        async def complete(self, system, messages, max_tokens=2000):  # type: ignore[no-untyped-def]
            raise extract_module.LLMError("down")

    monkeypatch.setattr(extract_module, "get_llm", lambda: Down())
    extracted = await extract_module.read_prescription([page], "1. Tab Metformin 500 mg BD x 30 days")
    assert extracted.method == "rules" and extracted.items[0].frequency == "twice a day (BD)"


async def test_a_pdf_page_sent_as_a_picture_is_read_from_its_own_text(
    client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch
) -> None:
    def no_ocr(image):  # type: ignore[no-untyped-def]
        raise AssertionError("read from the text that came with it")

    monkeypatch.setattr(ocr_module, "_ocr", no_ocr)
    blank = Image.new("RGB", (400, 500), "white")
    buffer = io.BytesIO()
    blank.save(buffer, "JPEG")
    response = await client.post(
        "/v1/documents",
        headers=bearer(user),
        data={"kind": "lab_report", "client_id": "pdf-page", "text": "Hemoglobin 16.5 g/dL 13.0 - 17.0\nUric Acid 5.5 mg/dL 3.4 - 7.0"},
        files={"file": ("page-0.jpg", buffer.getvalue(), "image/jpeg")},
    )
    document = (await client.get(f"/v1/documents/{response.json()['id']}", headers=bearer(user))).json()
    assert document["status"] == "ready", document
    assert {r["test"] for r in document["extracted"]["results"]} == {"Hemoglobin", "Uric Acid"}


def test_long_pdfs_say_what_was_read(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(ocr_module, "_ocr", lambda image: "")
    pages = [Image.new("RGB", (200, 260), "white") for _ in range(45)]
    buffer = io.BytesIO()
    pages[0].save(buffer, "PDF", save_all=True, append_images=pages[1:])
    reading = ocr_module.read_text(buffer.getvalue(), "application/pdf")
    assert reading.pages == 45 and len(reading.texts) == 40 and reading.notes == ["Only the first 40 of 45 pages were read."]
    assert ocr_module.sniff(buffer.getvalue()) == "application/pdf"


def test_file_types_come_from_the_bytes() -> None:
    assert ocr_module.sniff(lab_image()) == "image/png"
    assert ocr_module.sniff(b"\xff\xd8\xff\xe0rest") == "image/jpeg"
    assert ocr_module.sniff(b"\x00\x00\x00\x18ftypheic\x00\x00") == "image/heic"
    assert ocr_module.sniff(b"<html>") is None and ocr_module.sniff(b"") is None


async def test_a_document_deleted_while_read_stays_deleted(client: AsyncClient, user: dict, monkeypatch: pytest.MonkeyPatch) -> None:
    async def nothing(document_id):  # type: ignore[no-untyped-def]
        return None

    monkeypatch.setattr(jobs, "enqueue_document", nothing)
    created = (
        await client.post(
            "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("r.png", lab_image(), "image/png")}
        )
    ).json()
    original = ocr_module.read_text

    def delete_meanwhile(*args):  # type: ignore[no-untyped-def]
        reading = original(*args)
        asyncio.run_coroutine_threadsafe(remove(), loop).result()
        return reading

    async def remove() -> None:
        assert (await client.delete(f"/v1/documents/{created['id']}", headers=bearer(user))).status_code == 204

    loop = asyncio.get_running_loop()
    monkeypatch.setattr(pipeline, "read_text", delete_meanwhile)
    assert await pipeline.process_document(uuid.UUID(created["id"])) == "missing"
    assert (await client.get(f"/v1/documents/{created['id']}", headers=bearer(user))).status_code == 404
    assert pushes == []
