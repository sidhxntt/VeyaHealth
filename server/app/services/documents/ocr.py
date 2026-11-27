"""Turning an upload into text: the PDF's own text layer when it has one,
otherwise Tesseract OCR on each page or photo."""

import io

import pdfplumber
import pypdfium2 as pdfium
import pytesseract
from PIL import Image, ImageOps
from pillow_heif import register_heif_opener

register_heif_opener()

MAX_PAGES = 10


def _ocr(image: Image.Image) -> str:
    image = ImageOps.exif_transpose(image).convert("L")
    # Small photos read better a little larger.
    if max(image.size) < 1600:
        scale = 1600 / max(image.size)
        image = image.resize((int(image.width * scale), int(image.height * scale)))
    return pytesseract.image_to_string(image, config="--psm 6")


def read_text(data: bytes, content_type: str) -> tuple[str, int]:
    """The document's text and its page count."""
    if content_type == "application/pdf":
        with pdfplumber.open(io.BytesIO(data)) as pdf:
            pages = len(pdf.pages)
            text = "\n".join((page.extract_text() or "") for page in pdf.pages[:MAX_PAGES])
        if len(text.strip()) >= 40:
            return text, pages
        # A scanned PDF: render each page and read it.
        document = pdfium.PdfDocument(data)
        parts = [_ocr(document[index].render(scale=2).to_pil()) for index in range(min(len(document), MAX_PAGES))]
        return "\n".join(parts), pages
    with Image.open(io.BytesIO(data)) as image:
        return _ocr(image), 1
