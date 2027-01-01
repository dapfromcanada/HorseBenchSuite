"""Read the text of each page of a PDF. Standard library only (overseer 2026-12-17: no installs).

    extract_pages(data: bytes) -> list[str]     one text per page, in page order ("" = no text)

Raises NotPdf (no PDF header), Locked (password-protected) or Broken (can't find the pages).

What it reads: objects anywhere in the file (it scans for "N G obj", so a damaged cross-reference
table doesn't matter; a later copy of an object wins, as in an updated file), object streams
(PDF 1.5+), the page tree with inherited resources, page contents (one stream or a list),
FlateDecode / ASCIIHex / ASCII85 / LZW / RunLength filters, form XObjects inside a page, and text
shown with Tj, TJ, ' and ". Letters come from the font's ToUnicode map when it has one, else from
its encoding (WinAnsi, MacRoman, Standard, with /Differences glyph names).

What it doesn't: pictures of text (scanned pages give ""), fonts with neither a ToUnicode map nor
a known encoding (their letters are skipped), right-to-left and vertical text order, and
password-protected files (Locked).
"""

from __future__ import annotations

import base64
import re
import zlib
from dataclasses import dataclass, field


class PdfError(Exception):
    pass


class NotPdf(PdfError):
    pass


class Locked(PdfError):
    pass


class Broken(PdfError):
    pass


class TooBig(PdfError):
    """Its streams unpack to more than MAX_UNPACKED (audit E4: a small file of compressed
    zeros can unpack to gigabytes)."""


class Name(str):
    """/Name"""


class Op(str):
    """A bare keyword: an operator in a content stream, or true / false / null / R / obj ..."""


@dataclass(frozen=True)
class Ref:
    num: int
    gen: int


@dataclass
class Stream:
    meta: dict
    raw: bytes


WS = frozenset(b"\x00\t\n\x0c\r ")
DELIM = frozenset(b"()<>[]{}/%")
NUMBER = re.compile(rb"[+-]?(?:\d+\.?\d*|\.\d+)")
OBJ_START = re.compile(rb"(\d{1,10})\s+(\d{1,5})\s+obj\b")
MAX_DEPTH = 64
MAX_UNPACKED = 50 * 1024 * 1024  # all of one file's streams together, unpacked


# ------------------------------------------------------------------------------------------ lexer

class Lexer:
    def __init__(self, data: bytes, pos: int = 0) -> None:
        self.data, self.pos, self.n = data, pos, len(data)

    def skip_ws(self) -> None:
        d, n = self.data, self.n
        while self.pos < n:
            c = d[self.pos]
            if c in WS:
                self.pos += 1
            elif c == 0x25:  # % comment
                while self.pos < n and d[self.pos] not in (0x0A, 0x0D):
                    self.pos += 1
            else:
                return

    def token(self):
        """The next token, or None at the end. Strings come back as bytes, names as Name,
        numbers as int/float, everything else bare as Op (including '<<', '>>', '[', ']')."""
        self.skip_ws()
        d, n = self.data, self.n
        if self.pos >= n:
            return None
        c = d[self.pos]
        if c == 0x2F:  # /Name
            start = self.pos + 1
            self.pos = start
            while self.pos < n and d[self.pos] not in WS and d[self.pos] not in DELIM:
                self.pos += 1
            raw = d[start:self.pos]
            if b"#" in raw:
                raw = re.sub(rb"#([0-9A-Fa-f]{2})", lambda m: bytes([int(m.group(1), 16)]), raw)
            return Name(raw.decode("latin-1"))
        if c == 0x28:  # (string)
            return self._literal()
        if c == 0x3C:  # << or <hex>
            if self.pos + 1 < n and d[self.pos + 1] == 0x3C:
                self.pos += 2
                return Op("<<")
            end = d.find(b">", self.pos)
            if end < 0:
                end = n
            hexes = re.sub(rb"[^0-9A-Fa-f]", b"", d[self.pos + 1:end])
            self.pos = end + 1
            if len(hexes) % 2:
                hexes += b"0"
            return bytes.fromhex(hexes.decode())
        if c == 0x3E:
            if self.pos + 1 < n and d[self.pos + 1] == 0x3E:
                self.pos += 2
                return Op(">>")
            self.pos += 1
            return Op(">")
        if c in (0x5B, 0x5D, 0x7B, 0x7D):
            self.pos += 1
            return Op(chr(c))
        m = NUMBER.match(d, self.pos)
        if m and (m.end() >= n or d[m.end()] in WS or d[m.end()] in DELIM):
            self.pos = m.end()
            text = m.group()
            return float(text) if b"." in text else int(text)
        start = self.pos
        while self.pos < n and d[self.pos] not in WS and d[self.pos] not in DELIM:
            self.pos += 1
        if self.pos == start:  # a stray delimiter such as ')': step over it
            self.pos += 1
        return Op(d[start:self.pos].decode("latin-1"))

    def _literal(self) -> bytes:
        d, n = self.data, self.n
        self.pos += 1
        depth, out = 1, bytearray()
        while self.pos < n:
            c = d[self.pos]
            self.pos += 1
            if c == 0x5C:  # backslash
                if self.pos >= n:
                    break
                e = d[self.pos]
                self.pos += 1
                simple = {0x6E: 0x0A, 0x72: 0x0D, 0x74: 0x09, 0x62: 0x08, 0x66: 0x0C,
                          0x28: 0x28, 0x29: 0x29, 0x5C: 0x5C}
                if e in simple:
                    out.append(simple[e])
                elif 0x30 <= e <= 0x37:
                    digits = bytes([e])
                    while len(digits) < 3 and self.pos < n and 0x30 <= d[self.pos] <= 0x37:
                        digits += d[self.pos:self.pos + 1]
                        self.pos += 1
                    out.append(int(digits, 8) & 0xFF)
                elif e == 0x0D:  # line continuation
                    if self.pos < n and d[self.pos] == 0x0A:
                        self.pos += 1
                elif e == 0x0A:
                    pass
                else:
                    out.append(e)
            elif c == 0x28:
                depth += 1
                out.append(c)
            elif c == 0x29:
                depth -= 1
                if depth == 0:
                    break
                out.append(c)
            else:
                out.append(c)
        return bytes(out)


def parse_value(lex: Lexer, tok=None, refs: bool = True, depth: int = 0):
    """One whole value from the lexer: dicts and arrays built up, `N G R` made a Ref."""
    if depth > MAX_DEPTH:
        raise Broken("nested too deep")
    if tok is None:
        tok = lex.token()
    if isinstance(tok, Op):
        if tok == "<<":
            out: dict = {}
            while True:
                key = lex.token()
                if key is None or key == ">>":
                    return out
                if not isinstance(key, Name):
                    continue  # a damaged dict: skip what isn't a key
                out[str(key)] = parse_value(lex, refs=refs, depth=depth + 1)
        if tok == "[":
            items: list = []
            while True:
                t = lex.token()
                if t is None or t == "]":
                    return items
                items.append(parse_value(lex, t, refs=refs, depth=depth + 1))
        if tok == "true":
            return True
        if tok == "false":
            return False
        if tok == "null":
            return None
        return tok
    if refs and isinstance(tok, int) and tok >= 0:
        save = lex.pos
        gen = lex.token()
        if isinstance(gen, int) and gen >= 0:
            r = lex.token()
            if r == "R":
                return Ref(tok, gen)
        lex.pos = save
    return tok


# ------------------------------------------------------------------------------------------ filters

def _lzw(data: bytes, limit: int = MAX_UNPACKED) -> bytes:
    out = bytearray()
    table = [bytes([i]) for i in range(256)] + [b"", b""]
    width, bits, nbits, prev = 9, 0, 0, b""
    for byte in data:
        bits = (bits << 8) | byte
        nbits += 8
        while nbits >= width:
            nbits -= width
            code = (bits >> nbits) & ((1 << width) - 1)
            if code == 256:
                table, width, prev = table[:258], 9, b""
                continue
            if code == 257:
                return bytes(out)
            if code < len(table):
                entry = table[code]
                if prev:
                    table.append(prev + entry[:1])
            elif prev:
                entry = prev + prev[:1]
                table.append(entry)
            else:
                continue
            out += entry
            if len(out) > limit:
                raise TooBig("LZW data past the limit")
            prev = entry
            if len(table) >= (1 << width) - 1 and width < 12:
                width += 1
    return bytes(out)


def _run_length(data: bytes, limit: int = MAX_UNPACKED) -> bytes:
    out, i = bytearray(), 0
    while i < len(data):
        n = data[i]
        if n == 128:
            break
        if n < 128:
            out += data[i + 1:i + 2 + n]
            i += n + 2
        else:
            out += data[i + 1:i + 2] * (257 - n)
            i += 2
        if len(out) > limit:
            raise TooBig("run-length data past the limit")
    return bytes(out)


def _inflate(data: bytes, limit: int = MAX_UNPACKED) -> bytes:
    """Never unpacks more than limit + 1 bytes (audit E4); past the limit is TooBig.
    A stream cut short keeps what inflates; one with a bad check is read as raw deflate."""
    def run(wbits: int, body: bytes) -> bytes:
        out = zlib.decompressobj(wbits).decompress(body, limit + 1)
        if len(out) > limit:
            raise TooBig("compressed data past the limit")
        return out

    try:
        return run(15, data)
    except zlib.error:
        try:
            return run(-15, data[2:])
        except zlib.error:
            return b""


def _unpredict(data: bytes, parms: dict) -> bytes:
    """PNG predictors (xref and object streams sometimes use them)."""
    pred = parms.get("Predictor", 1) if isinstance(parms, dict) else 1
    if not isinstance(pred, int) or pred < 10:
        return data
    cols = parms.get("Columns", 1) or 1
    colors = parms.get("Colors", 1) or 1
    bpc = parms.get("BitsPerComponent", 8) or 8
    bpp = max(1, colors * bpc // 8)
    row_len = (cols * colors * bpc + 7) // 8
    out, prev = bytearray(), bytearray(row_len)
    for i in range(0, len(data), row_len + 1):
        kind, row = data[i], bytearray(data[i + 1:i + 1 + row_len])
        row.extend(b"\x00" * (row_len - len(row)))
        for j in range(row_len):
            left = row[j - bpp] if j >= bpp else 0
            up = prev[j]
            ul = prev[j - bpp] if j >= bpp else 0
            if kind == 1:
                row[j] = (row[j] + left) & 0xFF
            elif kind == 2:
                row[j] = (row[j] + up) & 0xFF
            elif kind == 3:
                row[j] = (row[j] + (left + up) // 2) & 0xFF
            elif kind == 4:
                p = left + up - ul
                pa, pb, pc = abs(p - left), abs(p - up), abs(p - ul)
                row[j] = (row[j] + (left if pa <= pb and pa <= pc else up if pb <= pc else ul)) & 0xFF
        out += row
        prev = row
    return bytes(out)


IMAGE_FILTERS = {"DCTDecode", "JPXDecode", "CCITTFaxDecode", "JBIG2Decode", "DCT", "CCF"}


def decode_stream(doc: "Document", s: Stream) -> bytes | None:
    """The stream's bytes with its filters undone; None for picture data we don't read.
    All of a file's streams together unpack to MAX_UNPACKED at most, or TooBig (audit E4). A
    stream read twice (a font on many pages) is unpacked and counted once."""
    key = id(s)
    if key in doc.decoded:
        return doc.decoded[key][1]
    data = _decode(doc, s, MAX_UNPACKED - doc.unpacked)
    doc.unpacked += len(data or b"")
    if doc.unpacked > MAX_UNPACKED:
        raise TooBig("the file's streams together are past the limit")
    doc.decoded[key] = (s, data)  # keeps s alive, so its id isn't reused
    return data


def _decode(doc: "Document", s: Stream, limit: int) -> bytes | None:
    filters = doc.resolve(s.meta.get("Filter"))
    parms = doc.resolve(s.meta.get("DecodeParms"))
    if not isinstance(filters, list):
        filters = [filters] if filters else []
    if not isinstance(parms, list):
        parms = [parms] * len(filters)
    data = s.raw
    for f, p in zip(filters, parms + [None] * (len(filters) - len(parms))):
        f = str(doc.resolve(f))
        p = doc.resolve(p) or {}
        if f in ("FlateDecode", "Fl"):
            data = _unpredict(_inflate(data, limit), p)
        elif f in ("ASCIIHexDecode", "AHx"):
            hexes = re.sub(rb"[^0-9A-Fa-f]", b"", data.split(b">")[0])
            data = bytes.fromhex((hexes + b"0" * (len(hexes) % 2)).decode())
        elif f in ("ASCII85Decode", "A85"):
            body = re.sub(rb"\s", b"", data)
            body = body[2:] if body.startswith(b"<~") else body
            body = body.split(b"~>")[0]
            try:
                data = base64.a85decode(body)
            except ValueError:
                return None
        elif f in ("LZWDecode", "LZW"):
            data = _unpredict(_lzw(data, limit), p)
        elif f in ("RunLengthDecode", "RL"):
            data = _run_length(data, limit)
        elif f in IMAGE_FILTERS or f == "Crypt":
            return None
        else:
            return None
    return data


# ------------------------------------------------------------------------------------------ document

@dataclass
class Document:
    data: bytes
    objects: dict = field(default_factory=dict)
    trailers: list = field(default_factory=list)
    unpacked: int = 0                                   # bytes its streams have unpacked to
    decoded: dict = field(default_factory=dict)         # id(stream) -> (stream, bytes)

    def resolve(self, value, depth: int = 0):
        while isinstance(value, Ref):
            if depth > MAX_DEPTH:
                return None
            value = self.objects.get(value.num)
            depth += 1
        return value


def _read_stream_body(doc: Document, lex: Lexer, meta: dict) -> bytes:
    d = doc.data
    pos = lex.pos
    if d.startswith(b"\r\n", pos):
        pos += 2
    elif d.startswith(b"\n", pos) or d.startswith(b"\r", pos):
        pos += 1
    length = meta.get("Length")
    if isinstance(length, int) and 0 <= length and d[pos + length:pos + length + 40].lstrip().startswith(b"endstream"):
        end = pos + length
        lex.pos = d.find(b"endstream", end) + 9
        return d[pos:end]
    end = d.find(b"endstream", pos)
    if end < 0:
        end = len(d)
        lex.pos = end
    else:
        lex.pos = end + 9
    body = d[pos:end]
    if body.endswith(b"\r\n"):
        body = body[:-2]
    elif body.endswith(b"\n") or body.endswith(b"\r"):
        body = body[:-1]
    return body


def load(data: bytes) -> Document:
    head = data[:1024]
    if b"%PDF-" not in head:
        raise NotPdf("no PDF header")
    doc = Document(data)
    pos, n = 0, len(data)
    while pos < n:
        m = OBJ_START.search(data, pos)
        if not m:
            break
        num = int(m.group(1))
        lex = Lexer(data, m.end())
        try:
            value = parse_value(lex)
            after = Lexer(data, lex.pos)
            t = after.token()
            if t == "stream" and isinstance(value, dict):
                lex.pos = after.pos
                value = Stream(value, _read_stream_body(doc, lex, value))
        except (Broken, RecursionError, ValueError, IndexError):
            pos = m.end()
            continue
        doc.objects[num] = value
        pos = max(lex.pos, m.end())

    for m in re.finditer(rb"trailer\s*<<", data):
        lex = Lexer(data, m.end() - 2)
        try:
            t = parse_value(lex)
        except (Broken, RecursionError, ValueError, IndexError):
            continue
        if isinstance(t, dict):
            doc.trailers.append(t)

    # Lengths given as references, now that every object is known: re-read those streams.
    for num, obj in list(doc.objects.items()):
        if isinstance(obj, Stream) and isinstance(obj.meta.get("Length"), Ref):
            length = doc.resolve(obj.meta["Length"])
            if isinstance(length, int) and 0 <= length < len(obj.raw):
                obj.raw = obj.raw[:length]

    # Objects inside object streams (not overriding an object already read directly).
    for obj in list(doc.objects.values()):
        if not (isinstance(obj, Stream) and doc.resolve(obj.meta.get("Type")) == "ObjStm"):
            continue
        body = decode_stream(doc, obj)
        count, first = doc.resolve(obj.meta.get("N")), doc.resolve(obj.meta.get("First"))
        if body is None or not isinstance(count, int) or not isinstance(first, int):
            continue
        lex = Lexer(body)
        pairs = []
        for _ in range(count):
            a, b = lex.token(), lex.token()
            if not isinstance(a, int) or not isinstance(b, int):
                break
            pairs.append((a, b))
        for num, off in pairs:
            if num in doc.objects and not _is_placeholder(doc.objects[num]):
                continue
            try:
                doc.objects[num] = parse_value(Lexer(body, first + off))
            except (Broken, RecursionError, ValueError, IndexError):
                continue

    # Cross-reference streams carry the trailer's keys too.
    for obj in doc.objects.values():
        if isinstance(obj, Stream) and doc.resolve(obj.meta.get("Type")) == "XRef":
            doc.trailers.append(obj.meta)
    return doc


def _is_placeholder(value) -> bool:
    return value is None


# ------------------------------------------------------------------------------------------ fonts

GLYPHS = {
    "space": " ", "exclam": "!", "quotedbl": '"', "numbersign": "#", "dollar": "$", "percent": "%",
    "ampersand": "&", "quotesingle": "'", "quoteright": "\u2019", "quoteleft": "\u2018",
    "parenleft": "(", "parenright": ")", "asterisk": "*", "plus": "+", "comma": ",", "hyphen": "-",
    "minus": "-", "period": ".", "slash": "/", "zero": "0", "one": "1", "two": "2", "three": "3",
    "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "colon": ":",
    "semicolon": ";", "less": "<", "equal": "=", "greater": ">", "question": "?", "at": "@",
    "bracketleft": "[", "backslash": "\\", "bracketright": "]", "asciicircum": "^",
    "underscore": "_", "grave": "`", "braceleft": "{", "bar": "|", "braceright": "}",
    "asciitilde": "~", "bullet": "\u2022", "endash": "\u2013", "emdash": "\u2014",
    "quotedblleft": "\u201c", "quotedblright": "\u201d", "degree": "\u00b0", "plusminus": "\u00b1",
    "multiply": "\u00d7", "divide": "\u00f7", "mu": "\u00b5", "copyright": "\u00a9",
    "registered": "\u00ae", "trademark": "\u2122", "fi": "fi", "fl": "fl", "ff": "ff",
    "ffi": "ffi", "ffl": "ffl", "ellipsis": "\u2026", "nbspace": " ", "eacute": "\u00e9",
    "egrave": "\u00e8", "agrave": "\u00e0", "ccedilla": "\u00e7", "onehalf": "\u00bd",
    "onequarter": "\u00bc", "threequarters": "\u00be",
}


def glyph_to_text(name: str) -> str:
    if len(name) == 1 and name.isalpha():
        return name
    if name in GLYPHS:
        return GLYPHS[name]
    m = re.fullmatch(r"uni([0-9A-Fa-f]{4})+", name)
    if m:
        hexes = name[3:]
        return "".join(chr(int(hexes[i:i + 4], 16)) for i in range(0, len(hexes), 4))
    m = re.fullmatch(r"u([0-9A-Fa-f]{4,6})", name)
    if m:
        return chr(int(m.group(1), 16))
    base = name.split(".")[0]
    if base != name:
        return glyph_to_text(base)
    return ""


BASE_CODECS = {"WinAnsiEncoding": "cp1252", "MacRomanEncoding": "mac_roman",
               "StandardEncoding": "latin-1", "PDFDocEncoding": "latin-1"}


class Font:
    """Turns a shown string's bytes into text."""

    def __init__(self, doc: Document, meta) -> None:
        meta = doc.resolve(meta) if meta is not None else {}
        meta = meta if isinstance(meta, dict) else {}
        self.two_byte = doc.resolve(meta.get("Subtype")) == "Type0"
        self.map: dict[bytes, str] = {}
        self.widths: list[int] = []
        tu = doc.resolve(meta.get("ToUnicode"))
        if isinstance(tu, Stream):
            body = decode_stream(doc, tu)
            if body:
                self._read_cmap(body)
        self._read_widths(doc, meta)
        self.codec = "latin-1"
        self.differences: dict[int, str] = {}
        enc = doc.resolve(meta.get("Encoding"))
        if isinstance(enc, Name) and str(enc) in BASE_CODECS:
            self.codec = BASE_CODECS[str(enc)]
        elif isinstance(enc, dict):
            base = doc.resolve(enc.get("BaseEncoding"))
            if isinstance(base, Name) and str(base) in BASE_CODECS:
                self.codec = BASE_CODECS[str(base)]
            diffs = doc.resolve(enc.get("Differences")) or []
            code = 0
            for item in diffs if isinstance(diffs, list) else []:
                item = doc.resolve(item)
                if isinstance(item, int):
                    code = item
                elif isinstance(item, Name):
                    self.differences[code] = glyph_to_text(str(item))
                    code += 1

    def _read_widths(self, doc: Document, meta: dict) -> None:
        """Glyph widths (thousandths of the font size), to tell a word gap from the next letter."""
        self.glyph_w: dict[int, float] = {}
        self.default_w = 500.0
        if self.two_byte:
            kids = doc.resolve(meta.get("DescendantFonts"))
            cid = doc.resolve(kids[0]) if isinstance(kids, list) and kids else None
            if not isinstance(cid, dict):
                return
            dw = doc.resolve(cid.get("DW"))
            self.default_w = float(dw) if isinstance(dw, (int, float)) else 1000.0
            w = doc.resolve(cid.get("W"))
            items = [doc.resolve(x) for x in w] if isinstance(w, list) else []
            i = 0
            while i + 1 < len(items):
                first, nxt = items[i], items[i + 1]
                if isinstance(first, int) and isinstance(nxt, list):
                    for k, width in enumerate(nxt):
                        width = doc.resolve(width)
                        if isinstance(width, (int, float)):
                            self.glyph_w[first + k] = float(width)
                    i += 2
                elif i + 2 < len(items) and all(isinstance(x, (int, float)) for x in items[i:i + 3]):
                    lo, hi, width = items[i:i + 3]
                    for code in range(int(lo), min(int(hi), int(lo) + 65536) + 1):
                        self.glyph_w[code] = float(width)
                    i += 3
                else:
                    i += 1
        else:
            first = doc.resolve(meta.get("FirstChar"))
            widths = doc.resolve(meta.get("Widths"))
            if isinstance(first, int) and isinstance(widths, list):
                for k, width in enumerate(widths):
                    width = doc.resolve(width)
                    if isinstance(width, (int, float)):
                        self.glyph_w[first + k] = float(width)

    def advance(self, raw: bytes) -> tuple[float, int]:
        """(width in thousandths of the font size, number of codes) of a shown string."""
        step = 2 if self.two_byte else 1
        codes = [int.from_bytes(raw[i:i + step], "big") for i in range(0, len(raw) - step + 1, step)]
        return sum(self.glyph_w.get(c, self.default_w) for c in codes), len(codes)

    def _read_cmap(self, body: bytes) -> None:
        lex = Lexer(body)
        stack: list = []
        widths: set[int] = set()
        while True:
            t = lex.token()
            if t is None:
                break
            if t == "begincodespacerange":
                while True:
                    a = lex.token()
                    if a is None or a == "endcodespacerange":
                        break
                    if isinstance(a, bytes):
                        widths.add(len(a))
            elif t == "beginbfchar":
                while True:
                    a = lex.token()
                    if a is None or a == "endbfchar":
                        break
                    b = parse_value(lex, refs=False)
                    if isinstance(a, bytes) and isinstance(b, bytes):
                        self.map[a] = _utf16(b)
                        widths.add(len(a))
            elif t == "beginbfrange":
                while True:
                    a = lex.token()
                    if a is None or a == "endbfrange":
                        break
                    b = lex.token()
                    c = parse_value(lex, refs=False)
                    if not (isinstance(a, bytes) and isinstance(b, bytes)):
                        continue
                    lo, hi, size = int.from_bytes(a, "big"), int.from_bytes(b, "big"), len(a)
                    widths.add(size)
                    if hi - lo > 65535:
                        continue
                    for i, code in enumerate(range(lo, hi + 1)):
                        key = code.to_bytes(size, "big")
                        if isinstance(c, list):
                            if i < len(c) and isinstance(c[i], bytes):
                                self.map[key] = _utf16(c[i])
                        elif isinstance(c, bytes) and c:
                            dst = bytearray(c)
                            last = int.from_bytes(dst[-2:] if len(dst) >= 2 else dst, "big") + i
                            if len(dst) >= 2:
                                dst[-2:] = (last & 0xFFFF).to_bytes(2, "big")
                            else:
                                dst[-1:] = bytes([last & 0xFF])
                            self.map[key] = _utf16(bytes(dst))
            else:
                stack.append(t)
        self.widths = sorted(widths) or ([2] if self.two_byte else [1])

    def text(self, raw: bytes) -> str:
        if self.map:
            out, i = [], 0
            sizes = self.widths or ([2] if self.two_byte else [1])
            while i < len(raw):
                for size in sizes:
                    piece = raw[i:i + size]
                    if piece in self.map:
                        out.append(self.map[piece])
                        i += size
                        break
                else:
                    if not self.two_byte:
                        out.append(self._simple(raw[i]))
                    i += sizes[0]
            return "".join(out)
        if self.two_byte:
            return ""  # a two-byte font with no map: its letters can't be known
        return "".join(self._simple(b) for b in raw)

    def _simple(self, b: int) -> str:
        if b in self.differences:
            return self.differences[b]
        return bytes([b]).decode(self.codec, "replace").replace("\ufffd", "")


def _utf16(b: bytes) -> str:
    if len(b) % 2:
        b = b"\x00" + b
    return b.decode("utf-16-be", "replace").replace("\ufffd", "")


# ------------------------------------------------------------------------------------------ pages

def page_list(doc: Document) -> list[tuple[dict, dict]]:
    """(page, inherited resources) for every page, in order."""
    root = None
    for t in reversed(doc.trailers):
        root = doc.resolve(t.get("Root"))
        if isinstance(root, dict):
            break
    if not isinstance(root, dict):
        root = next((o for o in reversed(list(doc.objects.values()))
                     if isinstance(o, dict) and doc.resolve(o.get("Type")) == "Catalog"), None)
    out: list[tuple[dict, dict]] = []
    seen: set[int] = set()

    def walk(node_ref, resources, depth: int) -> None:
        if depth > MAX_DEPTH:
            return
        if isinstance(node_ref, Ref):
            if node_ref.num in seen:
                return
            seen.add(node_ref.num)
        node = doc.resolve(node_ref)
        if not isinstance(node, dict):
            return
        res = doc.resolve(node.get("Resources"))
        res = res if isinstance(res, dict) else resources
        kids = doc.resolve(node.get("Kids"))
        kind = doc.resolve(node.get("Type"))
        if kind == "Pages" or (kind != "Page" and isinstance(kids, list)):
            for kid in kids if isinstance(kids, list) else []:
                walk(kid, res, depth + 1)
        else:
            out.append((node, res or {}))

    if isinstance(root, dict) and root.get("Pages") is not None:
        walk(root.get("Pages"), {}, 0)
    if not out:
        # No usable page tree: every page object, in object-number order.
        for num in sorted(doc.objects):
            o = doc.objects[num]
            if isinstance(o, dict) and doc.resolve(o.get("Type")) == "Page":
                res = doc.resolve(o.get("Resources"))
                out.append((o, res if isinstance(res, dict) else {}))
    return out


class PageText:
    """Runs a page's content stream and keeps the text shown, line by line."""

    def __init__(self, doc: Document) -> None:
        self.doc = doc
        self.lines: list[str] = []
        self.line: list[str] = []
        self.fonts: dict[int, Font] = {}

    def newline(self) -> None:
        self.lines.append("".join(self.line))
        self.line = []

    def space(self) -> None:
        if self.line and not self.line[-1].endswith(" "):
            self.line.append(" ")

    def font(self, resources: dict, name) -> Font:
        fonts = self.doc.resolve(resources.get("Font")) or {}
        ref = fonts.get(str(name)) if isinstance(fonts, dict) else None
        key = ref.num if isinstance(ref, Ref) else id(ref)
        if key not in self.fonts:
            self.fonts[key] = Font(self.doc, ref)
        return self.fonts[key]

    def run(self, content: bytes, resources: dict, depth: int = 0) -> None:
        if depth > 8:
            return
        lex = Lexer(content)
        operands: list = []
        font = Font(self.doc, None)
        # Where the text is, in text space: x of the line start, x after the last letter shown,
        # y of the line. A move right by more than a quarter of the font size is a word gap.
        size, char_sp, word_sp, leading = 12.0, 0.0, 0.0, 0.0
        line_x = cur_x = y = 0.0

        def num(v, default=0.0) -> float:
            return float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else default

        def move_to(new_x: float, new_y: float) -> None:
            nonlocal line_x, cur_x, y
            if abs(new_y - y) > max(0.5, size * 0.3):
                self.newline()
            elif new_x - cur_x > size * 0.25 or new_x < cur_x - size * 2:
                self.space()
            line_x = cur_x = new_x
            y = new_y

        def shown(raw) -> None:
            nonlocal cur_x
            if not isinstance(raw, bytes):
                return
            self.show(font, raw)
            width, count = font.advance(raw)
            spaces = 0 if font.two_byte else raw.count(b" ")
            cur_x += width / 1000.0 * size + char_sp * count + word_sp * spaces

        while True:
            tok = lex.token()
            if tok is None:
                break
            if isinstance(tok, Op) and tok not in ("<<", "[", "true", "false", "null"):
                op = str(tok)
                if op == "BI":  # inline picture: skip to EI
                    m = re.search(rb"\sID\s", content[lex.pos:])
                    start = lex.pos + (m.end() if m else 0)
                    e = re.search(rb"\sEI(?=[\s/\[<(]|$)", content[start:])
                    lex.pos = start + (e.end() if e else len(content) - start)
                elif op == "Tf" and len(operands) >= 2:
                    font = self.font(resources, operands[-2])
                    size = abs(num(operands[-1], 12.0)) or 12.0
                elif op == "Tc" and operands:
                    char_sp = num(operands[-1])
                elif op == "Tw" and operands:
                    word_sp = num(operands[-1])
                elif op == "TL" and operands:
                    leading = num(operands[-1])
                elif op == "Tj" and operands:
                    shown(operands[-1])
                elif op == "'" and operands:
                    move_to(line_x, y - (leading or size))
                    shown(operands[-1])
                elif op == '"' and len(operands) >= 3:
                    word_sp, char_sp = num(operands[-3]), num(operands[-2])
                    move_to(line_x, y - (leading or size))
                    shown(operands[-1])
                elif op == "TJ" and operands and isinstance(operands[-1], list):
                    for item in operands[-1]:
                        if isinstance(item, (int, float)) and not isinstance(item, bool):
                            gap = -item / 1000.0 * size
                            if gap > size * 0.2:
                                self.space()
                            cur_x += gap
                        else:
                            shown(item)
                elif op in ("Td", "TD") and len(operands) >= 2:
                    tx, ty = num(operands[-2]), num(operands[-1])
                    if op == "TD":
                        leading = -ty
                    move_to(line_x + tx, y + ty)
                elif op == "T*":
                    move_to(line_x, y - (leading or size))
                elif op == "Tm" and len(operands) >= 6:
                    move_to(num(operands[-2]), num(operands[-1]))
                elif op == "BT":
                    line_x = cur_x = 0.0
                elif op == "ET":
                    self.space()
                elif op == "Do" and operands:
                    self.form(resources, operands[-1], depth)
                operands = []
            else:
                try:
                    operands.append(parse_value(lex, tok, refs=False))
                except (Broken, RecursionError):
                    operands = []
        self.newline()

    def show(self, font: Font, raw) -> None:
        if isinstance(raw, bytes):
            self.line.append(font.text(raw))

    def form(self, resources: dict, name, depth: int) -> None:
        xobjects = self.doc.resolve(resources.get("XObject")) or {}
        x = self.doc.resolve(xobjects.get(str(name))) if isinstance(xobjects, dict) else None
        if isinstance(x, Stream) and self.doc.resolve(x.meta.get("Subtype")) == "Form":
            body = decode_stream(self.doc, x)
            if body:
                res = self.doc.resolve(x.meta.get("Resources"))
                self.run(body, res if isinstance(res, dict) else resources, depth + 1)


CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f\u200b\ufeff]")


def clean(text: str) -> str:
    """No control characters (the search marks words with chr(1) and chr(2)); one space between
    words; no blank lines at the ends."""
    text = CONTROL.sub("", text.replace("\t", " ").replace("\u00a0", " "))
    lines = [" ".join(line.split()) for line in text.split("\n")]
    out: list[str] = []
    for line in lines:
        if line or (out and out[-1]):
            out.append(line)
    return "\n".join(out).strip()


def extract_pages(data: bytes) -> list[str]:
    doc = load(data)
    for t in doc.trailers:
        if t.get("Encrypt") is not None:
            raise Locked("password-protected")
    pages = page_list(doc)
    if not pages:
        raise Broken("no pages")
    out = []
    for page, resources in pages:
        contents = doc.resolve(page.get("Contents"))
        parts = contents if isinstance(contents, list) else [contents]
        body = b""
        for part in parts:
            s = doc.resolve(part)
            if isinstance(s, Stream):
                piece = decode_stream(doc, s)
                if piece:
                    body += piece + b"\n"
        reader = PageText(doc)
        if body:
            reader.run(body, resources)
        out.append(clean("\n".join(reader.lines)))
    return out
