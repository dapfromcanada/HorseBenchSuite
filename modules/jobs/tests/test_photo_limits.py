"""Job photos are pictures only, up to 10 MB (outside audit C4; Derek, 2026-12-12).

The job-photos bucket's own limits (allowed_mime_types, file_size_limit) are checked by the
storage server, not by SQL, so this test uploads through the local API as Tom, the way the
tablet does. Runs only against the local stack (tools/local_stack.py refuses any other address).
Everything it uploads is removed afterwards with the service key.
"""

from __future__ import annotations

import json
import sys
import unittest
import urllib.error
import urllib.request
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "tests" / "known_answer"))

from local_stack import api_url_and_keys, call, require_local, test_password  # noqa: E402
from steps import PHOTO_JPEG  # noqa: E402  (a real 1x1 JPEG)

GRAND_RIVER = "d1000000-0000-4000-8000-000000000000"
OTHER_SHOP = "d2000000-0000-4000-8000-000000000000"
TOM = "tom.kowalczyk@grandriver.test"
BUCKET = "job-photos"
LIMIT = 10 * 1024 * 1024  # 10 MB


class PhotoLimits(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.api, cls.anon, cls.service = api_url_and_keys()
        code, body = call("POST", f"{cls.api}/auth/v1/token?grant_type=password", cls.anon,
                          {"email": TOM, "password": test_password()})
        if code != 200 or not isinstance(body, dict) or "access_token" not in body:
            raise AssertionError(f"Tom couldn't sign in (HTTP {code})")
        cls.token = body["access_token"]
        cls.run_id = uuid.uuid4()
        cls.paths: list[str] = []

    @classmethod
    def tearDownClass(cls) -> None:
        if cls.paths:
            call("DELETE", f"{cls.api}/storage/v1/object/{BUCKET}", cls.service, {"prefixes": cls.paths})

    def upload(self, folder: str, name: str, data: bytes, content_type: str) -> tuple[int, str]:
        path = f"{folder}/photo-limits-{self.run_id}/{name}"
        self.paths.append(path)
        url = f"{self.api}/storage/v1/object/{BUCKET}/{path}"
        require_local(url)
        req = urllib.request.Request(url, data=data, method="POST", headers={
            "apikey": self.anon, "Authorization": f"Bearer {self.token}",
            "Content-Type": content_type, "x-upsert": "false"})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                return resp.status, resp.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read().decode("utf-8", "replace")

    def test_small_jpeg_in_own_folder_is_accepted(self) -> None:
        code, text = self.upload(GRAND_RIVER, "small.jpg", PHOTO_JPEG, "image/jpeg")
        self.assertEqual(code, 200, text)

    def test_other_picture_types_are_accepted(self) -> None:
        for name, kind in (("p.png", "image/png"), ("p.heic", "image/heic"), ("p.webp", "image/webp")):
            with self.subTest(kind=kind):
                code, text = self.upload(GRAND_RIVER, name, PHOTO_JPEG, kind)
                self.assertEqual(code, 200, text)

    def test_program_is_refused(self) -> None:
        code, text = self.upload(GRAND_RIVER, "tool.exe", b"MZ" + b"\0" * 64, "application/x-msdownload")
        self.assertGreaterEqual(code, 400, text)
        self.assertIn("mime", text.lower(), text)

    def test_text_file_is_refused(self) -> None:
        code, text = self.upload(GRAND_RIVER, "notes.txt", b"not a photo", "text/plain")
        self.assertGreaterEqual(code, 400, text)
        self.assertIn("mime", text.lower(), text)

    def test_picture_over_10_mb_is_refused(self) -> None:
        big = PHOTO_JPEG + b"\0" * (11 * 1024 * 1024)
        code, text = self.upload(GRAND_RIVER, "big.jpg", big, "image/jpeg")
        self.assertGreaterEqual(code, 400, text)
        self.assertRegex(text.lower(), r"size|too large|exceed", text)

    def test_picture_at_10_mb_is_accepted(self) -> None:
        exact = PHOTO_JPEG + b"\0" * (LIMIT - len(PHOTO_JPEG))
        code, text = self.upload(GRAND_RIVER, "exact.jpg", exact, "image/jpeg")
        self.assertEqual(code, 200, text)

    def test_other_business_folder_is_still_refused(self) -> None:
        code, text = self.upload(OTHER_SHOP, "small.jpg", PHOTO_JPEG, "image/jpeg")
        self.assertGreaterEqual(code, 400, text)


if __name__ == "__main__":
    unittest.main()
