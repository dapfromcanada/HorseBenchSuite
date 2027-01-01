"""Write small, plain PDFs: the fake shop's sample manual and the converter's test files.

Standard library only. Each page is either text (Helvetica, WinAnsi, wrapped to the page) or, for
a "scanned" page, one small grey picture and no text at all. Content streams are compressed
(FlateDecode) unless asked not to, so the reader's inflate path is tested too.

    make_pdf(["page one text", "page two text"])         -> bytes
    make_pdf([None, None])                                 -> a 2-page "scanned" PDF (pictures only)
"""

from __future__ import annotations

import textwrap
import zlib

PAGE_W, PAGE_H = 612, 792  # US Letter, in points
MARGIN, SIZE, LEADING, WRAP = 72, 12, 16, 80


def _escape(text: str) -> bytes:
    raw = text.encode("cp1252", "replace")
    return raw.replace(b"\\", b"\\\\").replace(b"(", b"\\(").replace(b")", b"\\)")


def _text_content(text: str) -> bytes:
    lines: list[str] = []
    for para in text.split("\n"):
        lines.extend(textwrap.wrap(para, WRAP) or [""])
    out = [b"BT", f"/F1 {SIZE} Tf".encode(), f"{LEADING} TL".encode(),
           f"{MARGIN} {PAGE_H - MARGIN} Td".encode()]
    for line in lines:
        out.append(b"(" + _escape(line) + b") Tj T*")
    out.append(b"ET")
    return b"\n".join(out)


def _picture_content() -> bytes:
    return f"q {PAGE_W - 2 * MARGIN} 0 0 {PAGE_H - 2 * MARGIN} {MARGIN} {MARGIN} cm /Im1 Do Q".encode()


def make_pdf(pages: list[str | None], title: str = "", compress: bool = True) -> bytes:
    """A PDF with one page per item: text, or None for a picture-only ("scanned") page."""
    objects: list[bytes] = []  # objects[i] is object number i + 1

    def add(body: bytes) -> int:
        objects.append(body)
        return len(objects)

    def stream(data: bytes, extra: bytes = b"") -> bytes:
        if compress:
            data = zlib.compress(data)
            extra += b" /Filter /FlateDecode"
        return b"<< /Length %d%s >>\nstream\n" % (len(data), extra) + data + b"\nendstream"

    catalog = add(b"")  # filled in below
    pages_obj = add(b"")
    font = add(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
    grey = bytes([200]) * 64  # an 8 x 8 grey picture
    image = add(stream(grey, b" /Type /XObject /Subtype /Image /Width 8 /Height 8"
                             b" /ColorSpace /DeviceGray /BitsPerComponent 8"))
    kids = []
    for item in pages:
        content = add(stream(_text_content(item) if item is not None else _picture_content()))
        kids.append(add(b"<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] /Contents %d 0 R"
                        b" /Resources << /Font << /F1 %d 0 R >> /XObject << /Im1 %d 0 R >> >> >>"
                        % (pages_obj, PAGE_W, PAGE_H, content, font, image)))
    objects[catalog - 1] = b"<< /Type /Catalog /Pages %d 0 R >>" % pages_obj
    objects[pages_obj - 1] = (b"<< /Type /Pages /Kids [" + b" ".join(b"%d 0 R" % k for k in kids)
                              + b"] /Count %d >>" % len(kids))
    info = add(b"<< /Title (" + _escape(title) + b") /Producer (HorseBenchSuite test) >>") if title else 0

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for off in offsets:
        out += b"%010d 00000 n \n" % off
    out += b"trailer\n<< /Size %d /Root %d 0 R" % (len(objects) + 1, catalog)
    if info:
        out += b" /Info %d 0 R" % info
    out += b" >>\nstartxref\n%d\n%%%%EOF\n" % xref
    return bytes(out)
