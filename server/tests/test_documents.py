import io
from pathlib import Path

from httpx import AsyncClient
from PIL import Image, ImageDraw, ImageFont

from app.config import get_settings
from app.services.documents.extract import by_rules
from tests.conftest import bearer, sign_in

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
    stored = next(Path(get_settings().storage_dir).rglob("*.bin")).read_bytes()
    assert stored != data and b"PNG" not in stored[:16]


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
    unreadable = await client.post(
        "/v1/documents", headers=bearer(user), data={"kind": "lab_report"}, files={"file": ("a.png", b"not an image", "image/png")}
    )
    assert unreadable.status_code == 202
    document = (await client.get(f"/v1/documents/{unreadable.json()['id']}", headers=bearer(user))).json()
    assert document["status"] == "failed" and document["error"]


def test_scan_errors_in_test_names_are_fixed() -> None:
    text = "HbAlIc 6.4 % 4.0-5.6\nVitamin Bl2 180 pg/mL 200 - 900\nSomething Rare 3 U 1 - 5\n"
    names = [r.test for r in by_rules(text, "lab_report").results]
    assert names == ["HbA1c", "Vitamin B12", "Something Rare"]
