"""POST /convert's request body (audit E14, 2027-01-01): a Content-Length that is missing,
negative or not a number is refused with 400 at once and the body is never read. No local stack
needed: the service's API is a stand-in that must never be called.

Run from the repo root:
    python -m unittest discover -s modules/manuals/service/tests -v
"""

from __future__ import annotations

import json
import socket
import sys
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path

SERVICE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SERVICE))

from hbs_manuals import words  # noqa: E402
from hbs_manuals.server import make_handler  # noqa: E402


class NeverCalled:
    def __getattr__(self, name):
        raise AssertionError(f"the API was called ({name}) for a request that should be refused")


class RequestBody(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(NeverCalled()))
        cls.port = cls.server.server_address[1]
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.shutdown()
        cls.server.server_close()

    def post(self, length_header: bytes | None) -> tuple[int, dict]:
        """Send the headers only and keep the connection open: a server that waits for a body
        never answers, and the 5-second timeout fails the test."""
        head = b"POST /convert HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\n"
        if length_header is not None:
            head += b"Content-Length: " + length_header + b"\r\n"
        with socket.create_connection(("127.0.0.1", self.port), timeout=5) as s:
            s.sendall(head + b"\r\n")
            raw = b""
            try:
                while b"\r\n\r\n" not in raw or len(raw.split(b"\r\n\r\n", 1)[1]) < self._length(raw):
                    chunk = s.recv(65536)
                    if not chunk:
                        break
                    raw += chunk
            except socket.timeout:
                self.fail(f"no answer in 5 seconds for Content-Length {length_header!r}: the server waited for a body")
        status = int(raw.split(b" ", 2)[1])
        return status, json.loads(raw.split(b"\r\n\r\n", 1)[1] or b"null")

    @staticmethod
    def _length(raw: bytes) -> int:
        for line in raw.split(b"\r\n\r\n", 1)[0].split(b"\r\n"):
            if line.lower().startswith(b"content-length:"):
                return int(line.split(b":", 1)[1])
        return 0

    def test_negative_length_is_refused(self) -> None:
        self.assertEqual(self.post(b"-1"), (400, {"status": "error", "message": words.MISSING, "pages": 0}))

    def test_missing_length_is_refused(self) -> None:
        self.assertEqual(self.post(None)[0], 400)

    def test_a_length_that_isnt_a_number_is_refused(self) -> None:
        self.assertEqual(self.post(b"lots")[0], 400)

    def test_too_long_is_still_refused(self) -> None:
        self.assertEqual(self.post(b"999999999")[0], 400)


if __name__ == "__main__":
    unittest.main()
