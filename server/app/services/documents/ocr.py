"""Turning an upload into text: each PDF page's own text layer when it has one (or the one the app sent with a PDF
page it rendered as a picture), otherwise Tesseract OCR on that page, and OCR on photos. Pages are read as English; a page whose script is Devanagari is read again as Hindi and
English when the image has Tesseract's `hin` pack (reading every page with both splits English table rows apart)."""

import io
import logging
from dataclasses import dataclass, field
from functools import lru_cache

import pdfplumber
import pypdfium2 as pdfium
import pytesseract
from PIL import Image, ImageOps
from pillow_heif import register_heif_opener

register_heif_opener()

log = logging.getLogger(__name__)

# Pages read per document (a PDF's, or all of a scan's together): a long lab report whole.
MAX_PAGES = 40
# A PDF page with less text than this in its text layer is a scan (or a scanned table under a typed header): OCR it.
MIN_PAGE_TEXT = 40


@dataclass
class Reading:
    # Each page's text, in order.
    texts: list[str]
    # Pages in the file, read or not.
    pages: int
    # What wasn't read, for the result's notes.
    notes: list[str] = field(default_factory=list)

    @property
    def text(self) -> str:
        return "\n".join(self.texts)


@lru_cache
def installed() -> frozenset[str]:
    """Tesseract's language packs in this image (`eng` always; `hin` and `osd` when installed)."""
    try:
        return frozenset(pytesseract.get_languages(config=""))
    except Exception:
        log.warning("couldn't list Tesseract's languages; reading English only")
        return frozenset({"eng"})


def _devanagari(image: Image.Image) -> bool:
    """Whether the page is written in Devanagari (Hindi, Marathi), by Tesseract's script detection. Too little text
    to tell, or no detector installed: no."""
    if "osd" not in installed():
        return False
    try:
        return "Script: Devanagari" in pytesseract.image_to_osd(image, config="--psm 0")
    except pytesseract.TesseractError:
        return False


def _ocr(image: Image.Image) -> str:
    image = ImageOps.exif_transpose(image).convert("L")
    # Small photos read better a little larger.
    if max(image.size) < 1600:
        scale = 1600 / max(image.size)
        image = image.resize((int(image.width * scale), int(image.height * scale)))
    lang = "hin+eng" if "hin" in installed() and _devanagari(image) else "eng"
    return pytesseract.image_to_string(image, lang=lang, config="--psm 6")


def sniff(data: bytes) -> str | None:
    """The file's type from its first bytes (what the app says it is isn't trusted): JPEG, PNG, HEIC/HEIF or PDF."""
    if data.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if data.lstrip()[:5] == b"%PDF-":
        return "application/pdf"
    if len(data) >= 12 and data[4:8] == b"ftyp":
        brand = data[8:12]
        if brand in {b"heic", b"heix", b"heim", b"heis", b"hevc", b"hevx"}:
            return "image/heic"
        if brand in {b"mif1", b"msf1", b"heif"}:
            return "image/heif"
    return None


def usable(layer: str) -> bool:
    """Whether a page's own text can be read instead of OCR: enough of it, and real words. A PDF whose fonts carry
    no letter map gives glyph codes ("(cid:12)(cid:7)") or strings of symbols: that page is read by OCR instead."""
    text = layer.strip()
    if len(text) < MIN_PAGE_TEXT:
        return False
    if text.count("(cid:") >= 3:
        return False
    solid = [character for character in text if not character.isspace()]
    return sum(character.isalnum() for character in solid) >= 0.4 * len(solid)


def read_text(data: bytes, content_type: str, limit: int = MAX_PAGES, layer: str | None = None) -> Reading:
    """The file's text by page, its page count, and a note when pages were left out. Reads at most `limit` pages.
    `layer`: a picture's own text, sent by the app when the picture is a PDF page it rendered (the PDF's text,
    exact): used instead of OCR when there's enough of it."""
    if layer is not None and content_type != "application/pdf" and usable(layer):
        return Reading([layer], 1)
    if content_type == "application/pdf":
        parts: list[str] = []
        with pdfplumber.open(io.BytesIO(data)) as pdf:
            pages = len(pdf.pages)
            layers = [(page.extract_text() or "") for page in pdf.pages[:limit]]
        rendered = None
        for index, layer in enumerate(layers):
            if usable(layer):
                parts.append(layer)
                continue
            # A scanned page (or one with only a typed header): render it and read it.
            rendered = rendered or pdfium.PdfDocument(data)
            parts.append(_ocr(rendered[index].render(scale=2).to_pil()))
        notes = [f"Only the first {limit} of {pages} pages were read."] if pages > limit else []
        return Reading(parts, pages, notes)
    with Image.open(io.BytesIO(data)) as image:
        return Reading([_ocr(image)], 1)
