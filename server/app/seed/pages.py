"""Draws a demo document's page: a plain paper page with the issuer's header, the
patient and date, the title and a table of results or medicines. The text comes from
the document record (`extractedText`: issuer, title, then one line per table row with
cells two spaces apart), so the page always says what the record says."""

import io
from datetime import datetime

from PIL import Image, ImageDraw, ImageFont

SIZE = (900, 1200)
ACCENT = {"prescription": (242, 163, 94), "labReport": (240, 138, 184)}


def _font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    return ImageFont.load_default(size=size)


def render(kind_id: str, extracted_text: str, patient: str, day: datetime) -> bytes:
    lines = extracted_text.split("\n")
    issuer = lines[0] if lines else ""
    title = lines[1] if len(lines) > 1 else ""
    rows = [line.split("  ") for line in lines[2:]]

    image = Image.new("RGB", SIZE, "white")
    draw = ImageDraw.Draw(image)
    accent = ACCENT.get(kind_id, ACCENT["labReport"])
    # The accent at 16% over white, then a solid rule under the header.
    draw.rectangle((0, 0, SIZE[0], 150), fill=tuple(round(255 - (255 - c) * 0.16) for c in accent))
    draw.rectangle((0, 150, SIZE[0], 154), fill=accent)

    def text(value: str, x: int, y: int, size: int, bold: bool = False, color: tuple[int, int, int] = (0, 0, 0)) -> None:
        draw.text((x, y), value, font=_font(size), fill=color, stroke_width=1 if bold else 0, stroke_fill=color)

    grey, dark = (128, 128, 128), (85, 85, 85)
    text(issuer, 60, 44, 34, bold=True)
    text("Outpatient prescription" if kind_id == "prescription" else "Laboratory report", 60, 92, 20, color=dark)
    text(f"Patient: {patient}", 60, 190, 22)
    text(f"Date: {day.strftime('%-d %B %Y')}", 520, 190, 22)
    text(title, 60, 260, 32, bold=True)

    columns = (60, 430, 690)
    edges = (*columns[1:], SIZE[0] - 60)
    y = 340
    for index, row in enumerate(rows):
        for column, cell in enumerate(row[: len(columns)]):
            # The built-in font has no multiplication sign (it drew a box), and a long dose ran into the next
            # column (18 Dec): an "x", and the cell set smaller until it fits its own column.
            cell = cell.replace("\u00d7", "x")
            size = 20 if index == 0 else 22
            while size > 14 and draw.textlength(cell, font=_font(size)) > edges[column] - columns[column] - 16:
                size -= 1
            text(cell, columns[column], y, size, bold=index == 0, color=dark if index == 0 else (0, 0, 0))
        draw.rectangle((60, y + 44, SIZE[0] - 60, y + 45), fill=(224, 224, 224))
        y += 64

    draw.rectangle((560, 1060, 840, 1061), fill=(191, 191, 191))
    text("Signature", 560, 1072, 18, color=grey)

    out = io.BytesIO()
    image.save(out, format="JPEG", quality=85)
    return out.getvalue()
