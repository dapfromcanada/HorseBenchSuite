"""The converter (modules/manuals/SPEC.md "Tests": service/tests/test_convert.py): a 3-page text PDF
gives 3 pages with the right text; a scanned PDF fails with the reason; a non-PDF is refused.
Plus the PDF shapes real manuals use (compressed pages, kerned text, hex strings, a Unicode font
map, object streams, nested page lists), and broken, locked and too-big files.

Needs nothing: no database, no network. Run from the repo root:
    python -m unittest discover -s modules/manuals/service/tests -v
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVICE))

from hbs_manuals import words  # noqa: E402
from hbs_manuals.convert import MAX_BYTES, convert  # noqa: E402
from hbs_manuals.pdf_write import make_pdf  # noqa: E402

THREE = [
    "Grand River Shop Compressor Service Manual. Read this manual before you service the compressor.",
    "Cylinder head and valves. Torque the head bolts to 35 ft-lb. Tighten them in a cross pattern.",
    "Daily and monthly checks. Drain water from the tank every day.",
]


def squash(text: str) -> str:
    return " ".join(text.split())


def raw_pdf(objects: list[bytes], root: int = 1, trailer_extra: bytes = b"") -> bytes:
    """A PDF from hand-written objects (object i + 1 = objects[i]), with a correct xref."""
    out = bytearray(b"%PDF-1.5\n")
    offsets = []
    for i, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for off in offsets:
        out += b"%010d 00000 n \n" % off
    out += b"trailer\n<< /Size %d /Root %d 0 R%s >>\nstartxref\n%d\n%%%%EOF\n" % (
        len(objects) + 1, root, trailer_extra, xref)
    return bytes(out)


def stream(data: bytes, extra: bytes = b"", deflate: bool = False) -> bytes:
    if deflate:
        data = zlib.compress(data)
        extra += b" /Filter /FlateDecode"
    return b"<< /Length %d%s >>\nstream\n" % (len(data), extra) + data + b"\nendstream"


class ThreePages(unittest.TestCase):
    def test_three_page_text_pdf_gives_three_pages(self) -> None:
        r = convert(make_pdf(THREE))
        self.assertEqual(r.status, "ready", r.reason)
        self.assertEqual(len(r.pages), 3)
        for got, want in zip(r.pages, THREE):
            self.assertEqual(squash(got), want)
        self.assertIn("Torque the head bolts to 35 ft-lb.", squash(r.pages[1]))

    def test_uncompressed_pages_read_the_same(self) -> None:
        r = convert(make_pdf(THREE, compress=False))
        self.assertEqual([squash(p) for p in r.pages], THREE)

    def test_long_text_wrapped_on_the_page_reads_as_one_text(self) -> None:
        long = " ".join(["Check the belt tension and the guard."] * 12)
        r = convert(make_pdf([long]))
        self.assertEqual(squash(r.pages[0]), long)

    def test_a_blank_page_among_text_pages_stays_in_its_place(self) -> None:
        r = convert(make_pdf(["First.", None, "Third."]))
        self.assertEqual(r.status, "ready")
        self.assertEqual([squash(p) for p in r.pages], ["First.", "", "Third."])


class Scanned(unittest.TestCase):
    def test_scanned_pdf_fails_with_the_reason(self) -> None:
        r = convert(make_pdf([None, None]))
        self.assertEqual(r.status, "failed")
        self.assertEqual(r.reason, words.SCANNED)
        self.assertEqual(r.reason, "We couldn't read any text in this PDF. Scanned manuals aren't supported yet.")
        self.assertEqual(len(r.pages), 2, "the page count is still known")


class NotAPdf(unittest.TestCase):
    def test_a_word_file_is_refused(self) -> None:
        docx = b"PK\x03\x04\x14\x00\x06\x00" + b"\x00" * 200  # a .docx is a zip
        r = convert(docx)
        self.assertEqual((r.status, r.reason), ("failed", "Upload a PDF."))

    def test_plain_text_is_refused(self) -> None:
        self.assertEqual(convert(b"Torque the head bolts to 35 ft-lb.").reason, words.NOT_PDF)

    def test_empty_file_is_refused(self) -> None:
        self.assertEqual(convert(b"").reason, words.NOT_PDF)

    def test_too_big_is_refused(self) -> None:
        r = convert(b"%PDF-1.4\n" + b" " * (MAX_BYTES - 8))
        self.assertEqual((r.status, r.reason), ("failed", "That file is too big. Keep it under 50 MB."))

    def test_a_broken_pdf_fails_with_words_not_a_crash(self) -> None:
        r = convert(b"%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R\n")
        self.assertEqual((r.status, r.reason), ("failed", words.BROKEN))

    def test_a_locked_pdf_fails_with_words(self) -> None:
        pdf = raw_pdf([b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [] /Count 0 >>",
                       b"<< /Filter /Standard /V 1 /R 2 /O <00> /U <00> /P -4 >>"],
                      trailer_extra=b" /Encrypt 3 0 R")
        self.assertEqual(convert(pdf).reason, words.LOCKED)


class CompressionBomb(unittest.TestCase):
    """Audit E4 (2027-01-01): a small file that unpacks to more than 50 MB fails with words; the
    converter never unpacks it all, and the next file still reads."""

    def doc(self, contents: list[bytes], flt: bytes = b"") -> bytes:
        n = len(contents)
        objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
                b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents [%s]"
                b" /Resources << /Font << /F1 4 0 R >> >> >>" % b" ".join(b"%d 0 R" % (5 + i) for i in range(n)),
                b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
        for c in contents:
            objs.append(b"<< /Length %d%s >>\nstream\n" % (len(c), flt) + c + b"\nendstream")
        return raw_pdf(objs)

    def test_one_stream_past_50_mb_fails_with_words(self) -> None:
        bomb = zlib.compress(b"BT /F1 12 Tf (x) Tj ET\n" + b" " * (51 * 1024 * 1024), 9)
        pdf = self.doc([bomb], b" /Filter /FlateDecode")
        self.assertLess(len(pdf), 1024 * 1024, "the file itself is small")
        r = convert(pdf)
        self.assertEqual((r.status, r.reason), ("failed", "This file is too big to read."))
        self.assertEqual(r.reason, words.TOO_BIG_TO_READ)

    def test_many_streams_adding_up_past_50_mb_fail_too(self) -> None:
        part = zlib.compress(b"BT /F1 12 Tf (x) Tj ET\n" + b" " * (9 * 1024 * 1024), 9)
        r = convert(self.doc([part] * 6, b" /Filter /FlateDecode"))
        self.assertEqual((r.status, r.reason), ("failed", words.TOO_BIG_TO_READ))

    def test_run_length_past_50_mb_fails_too(self) -> None:
        # Run-length: 2 bytes give 128 copies of one byte.
        rl = b"\x81 " * (420 * 1024) + b"\x80"
        r = convert(self.doc([rl], b" /Filter /RunLengthDecode"))
        self.assertEqual((r.status, r.reason), ("failed", words.TOO_BIG_TO_READ))

    def test_a_file_under_the_limit_still_reads_and_the_next_file_too(self) -> None:
        part = zlib.compress(b"BT /F1 12 Tf 72 700 Td (Under the limit.) Tj ET\n" + b" " * (20 * 1024 * 1024), 9)
        r = convert(self.doc([part], b" /Filter /FlateDecode"))
        self.assertEqual((r.status, squash(r.pages[0])), ("ready", "Under the limit."))
        self.assertEqual(convert(make_pdf(THREE)).status, "ready")


class RealManualShapes(unittest.TestCase):
    """Shapes the writer above doesn't make, written by hand."""

    def page_doc(self, content: bytes, font: bytes = b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
                 extra_objects: list[bytes] | None = None, deflate: bool = True) -> bytes:
        objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
                b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R"
                b" /Resources << /Font << /F1 5 0 R >> >> >>",
                stream(content, deflate=deflate),
                font]
        return raw_pdf(objs + (extra_objects or []))

    def test_kerned_text_and_hex_strings(self) -> None:
        content = b"BT /F1 12 Tf 72 700 Td [(Tor) 30 (que) -400 (the)] TJ ( ) Tj <68656164> Tj ET"
        r = convert(self.page_doc(content))
        self.assertEqual(squash(r.pages[0]), "Torque the head")

    def test_escapes_in_strings(self) -> None:
        content = rb"BT /F1 12 Tf 72 700 Td (Use \(SAE 30\) oil \\ not \050grease\051.) Tj ET"
        self.assertEqual(squash(convert(self.page_doc(content)).pages[0]), r"Use (SAE 30) oil \ not (grease).")

    def test_lines_moved_down_are_separate_lines(self) -> None:
        content = b"BT /F1 12 Tf 72 700 Td (Head bolts) Tj 0 -16 Td (35 ft-lb) Tj ET"
        page = convert(self.page_doc(content)).pages[0]
        self.assertEqual([squash(line) for line in page.splitlines() if line.strip()], ["Head bolts", "35 ft-lb"])

    def test_unicode_font_map(self) -> None:
        # A two-byte font (Type0, Identity-H) whose ToUnicode map gives the letters.
        cmap = (b"/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n"
                b"1 begincodespacerange <0000> <FFFF> endcodespacerange\n"
                b"2 beginbfchar <0001> <0054> <0002> <006F> endbfchar\n"
                b"1 beginbfrange <0003> <0005> <0072> endbfrange\n"
                b"1 beginbfrange <0010> <0011> [<00B0> <0046>] endbfrange\n"
                b"endcmap CMapName currentdict /CMap defineresource pop end end")
        font = b"<< /Type /Font /Subtype /Type0 /BaseFont /Arial /Encoding /Identity-H /ToUnicode 6 0 R >>"
        content = b"BT /F1 12 Tf 72 700 Td [<000100020003> -500 <00100011>] TJ ET"
        r = convert(self.page_doc(content, font=font, extra_objects=[stream(cmap, deflate=True)]))
        self.assertEqual(squash(r.pages[0]), "Tor \u00b0F")

    def test_letters_placed_one_by_one_read_as_words(self) -> None:
        # Browsers' "Print to PDF" place nearly every letter with its own Td, measured with the
        # font's widths (/W). A move the size of the letter is no gap; a wider one is a space.
        cmap = (b"1 begincodespacerange <0000> <FFFF> endcodespacerange\n"
                b"1 beginbfrange <0041> <005A> <0041> endbfrange\n")
        font = (b"<< /Type /Font /Subtype /Type0 /BaseFont /Sans /Encoding /Identity-H /ToUnicode 6 0 R"
                b" /DescendantFonts [7 0 R] >>")
        cid = b"<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Sans /DW 1000 /W [65 [500 600] 72 72 700] >>"
        # A (500) B (600) then a gap, then H (700): at size 20, A is 10 wide and B is 12.
        content = (b"BT /F1 20 Tf 1 0 0 1 72 700 Tm <0041> Tj 10 0 Td <0042> Tj 12 0 Td"
                   b" 30 0 Td <0048> Tj 14 0 Td <0041> Tj ET")
        r = convert(self.page_doc(content, font=font, extra_objects=[stream(cmap), cid]))
        self.assertEqual(squash(r.pages[0]), "AB HA")

    def test_differences_encoding(self) -> None:
        font = (b"<< /Type /Font /Subtype /Type1 /BaseFont /Custom"
                b" /Encoding << /Type /Encoding /BaseEncoding /WinAnsiEncoding /Differences [65 /T /o /r /q /u /e] >> >>")
        content = b"BT /F1 12 Tf 72 700 Td (ABCDEF) Tj ET"
        self.assertEqual(squash(convert(self.page_doc(content, font=font)).pages[0]), "Torque")

    def test_object_streams_and_nested_page_lists(self) -> None:
        # Pages 1 and 2 under a middle Pages node that holds the font for both; objects 3-6 sit
        # inside an object stream (PDF 1.5).
        inner = [b"<< /Type /Pages /Parent 2 0 R /Kids [4 0 R 5 0 R] /Count 2"
                 b" /Resources << /Font << /F1 6 0 R >> >> >>",
                 b"<< /Type /Page /Parent 3 0 R /Contents 8 0 R >>",
                 b"<< /Type /Page /Parent 3 0 R /Contents 9 0 R >>",
                 b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
        header, body = b"", b""
        for num, obj in zip(range(3, 7), inner):
            header += b"%d %d " % (num, len(body))
            body += obj + b"\n"
        objstm = stream(header + body, b" /Type /ObjStm /N 4 /First %d" % len(header), deflate=True)
        objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
                b"<< /Type /Pages /Kids [3 0 R] /Count 2 >>",
                b"null", b"null", b"null", b"null",  # 3-6 are in the object stream (7)
                objstm,
                stream(b"BT /F1 12 Tf 72 700 Td (Page one.) Tj ET", deflate=True),
                stream(b"BT /F1 12 Tf 72 700 Td (Page two.) Tj ET", deflate=True)]
        pdf = raw_pdf(objs)
        # Take the plain objects 3-6 out, as a real writer would: only the object stream has them.
        for num in range(3, 7):
            pdf = pdf.replace(b"%d 0 obj\nnull\nendobj\n" % num, b"")
        r = convert(pdf)
        self.assertEqual([squash(p) for p in r.pages], ["Page one.", "Page two."])

    def test_contents_as_a_list_of_streams(self) -> None:
        objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
                b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                b"<< /Type /Page /Parent 2 0 R /Contents [4 0 R 5 0 R] /Resources << /Font << /F1 6 0 R >> >> >>",
                stream(b"BT /F1 12 Tf 72 700 Td (Drain the) Tj", deflate=True),
                stream(b"( tank.) Tj ET"),
                b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
        self.assertEqual(squash(convert(raw_pdf(objs)).pages[0]), "Drain the tank.")

    def test_control_characters_are_taken_out(self) -> None:
        # The search snippet marks words with chr(1) and chr(2): a page must never hold them.
        content = b"BT /F1 12 Tf 72 700 Td (Head\x01 bolts\x02\x07) Tj ET"
        page = convert(self.page_doc(content, deflate=False)).pages[0]
        self.assertEqual(squash(page), "Head bolts")
        self.assertFalse(any(ord(c) < 32 and c not in "\n\t" for c in page))

    def test_inline_pictures_are_skipped(self) -> None:
        content = b"q BI /W 2 /H 2 /CS /G /BPC 8 ID \x00\xff(\x00\xff EI Q BT /F1 12 Tf 72 700 Td (After the picture.) Tj ET"
        self.assertEqual(squash(convert(self.page_doc(content, deflate=False)).pages[0]), "After the picture.")


class SampleManuals(unittest.TestCase):
    """The fake shops' sample manuals: the committed files are up to date, and each PDF reads
    back to exactly the page texts the seed stores (so the seed's pages are what the file says)."""

    def test_files_are_up_to_date(self) -> None:
        done = subprocess.run([sys.executable, str(SERVICE / "sample" / "make_sample.py"), "--check"],
                              capture_output=True, text=True, timeout=60)
        self.assertEqual(done.returncode, 0, done.stdout)

    def test_each_pdf_reads_back_to_its_pages(self) -> None:
        doc = json.loads((SERVICE / "sample" / "sample_manuals.json").read_text(encoding="utf-8"))
        for m in doc["rows"]:
            data = (SERVICE / "sample" / m["file"]).read_bytes()
            self.assertEqual(len(data), m["file_bytes"])
            r = convert(data)
            self.assertEqual(r.status, "ready", m["title"])
            self.assertEqual([squash(p) for p in r.pages], m["pages"], m["title"])
        gr = next(m for m in doc["rows"] if m["model"] == "GR-200")
        self.assertEqual(gr["title"], "Grand River Shop Compressor GR-200 Service Manual")
        self.assertEqual(len(gr["pages"]), 3)
        self.assertIn("Torque the head bolts to 35 ft-lb.", gr["pages"][1])
        other = [m for m in doc["rows"] if m["client_id"] == "d2000000-0000-4000-8000-000000000000"]
        self.assertTrue(other and not any("torque" in p.lower() for m in other for p in m["pages"]),
                        "Other Shop's sample says nothing about torque")


class CommandLine(unittest.TestCase):
    def run_cli(self, data: bytes) -> tuple[int, dict]:
        with tempfile.TemporaryDirectory() as d:
            f = Path(d) / "m.pdf"
            f.write_bytes(data)
            done = subprocess.run([sys.executable, "-m", "hbs_manuals.convert", "--json", str(f)],
                                  cwd=SERVICE, capture_output=True, text=True, timeout=60)
        return done.returncode, json.loads(done.stdout)

    def test_ready_is_exit_0(self) -> None:
        code, out = self.run_cli(make_pdf(THREE))
        self.assertEqual((code, out["status"], out["counts"]["pages"]), (0, "pass", 3))

    def test_scanned_is_exit_2_with_the_reason(self) -> None:
        code, out = self.run_cli(make_pdf([None]))
        self.assertEqual((code, out["status"]), (2, "fail"))
        self.assertEqual(out["problems"], [words.SCANNED])


if __name__ == "__main__":
    unittest.main()
