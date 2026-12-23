"""Tests for tools/slots.py: each test slot gets its own name and ports, and nothing else changes."""

from __future__ import annotations

import re
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))

import slots  # noqa: E402

CONFIG = (ROOT / "supabase" / "config.jsonc").read_text(encoding="utf-8")


def live_ports(text: str) -> dict[str, list[int]]:
    found: dict[str, list[int]] = {}
    for key, value in re.findall(r'(?m)^\s*"(\w*port)"\s*:\s*(\d+)', text):
        found.setdefault(key, []).append(int(value))
    return found


class PatchConfig(unittest.TestCase):
    def test_project_id_per_slot(self):
        for n in slots.SLOTS:
            out = slots.patch_config(CONFIG, n)
            self.assertIn(f'"project_id": "HBS_slot{n}"', out)
            self.assertNotIn('"project_id": "HorseBenchSuite"', out)

    def test_every_live_port_moves_per_slot(self):
        before = live_ports(CONFIG)
        self.assertIn(54321, before["port"])  # the api port is there to move
        for n in slots.SLOTS:
            after = live_ports(slots.patch_config(CONFIG, n))
            self.assertEqual(sorted(before), sorted(after))
            for key in before:
                self.assertEqual([slots.port_for(p, n) for p in before[key]], after[key], key)
        self.assertEqual(44321, slots.port_for(54321, 1))
        self.assertEqual(46321, slots.port_for(54321, 3))
        self.assertEqual(9083, slots.port_for(8083, 1))

    def test_no_slot_port_in_windows_dynamic_range(self):
        # 2026-12-13: the Claude app held 56321 (an ordinary outgoing connection) and slot 2 failed.
        for n in slots.SLOTS:
            ports = sum(live_ports(slots.patch_config(CONFIG, n)).values(), [])
            self.assertTrue(all(p < slots.DYNAMIC_FIRST for p in ports), (n, ports))

    def test_three_slots_and_main_share_no_port(self):
        seen = set(sum(live_ports(CONFIG).values(), []))
        for n in slots.SLOTS:
            ports = set(sum(live_ports(slots.patch_config(CONFIG, n)).values(), []))
            self.assertFalse(seen & ports, f"slot {n} reuses {seen & ports}")
            seen |= ports

    def test_web_ports_follow_the_slot(self):
        out = slots.patch_config(CONFIG, 2)
        self.assertIn('"site_url": "http://127.0.0.1:3020"', out)
        urls = re.search(r'"additional_redirect_urls"\s*:\s*\[([^\]]*)\]', out).group(1)
        for url in ("http://127.0.0.1:3020/**", "http://127.0.0.1:3021/**",
                    "http://127.0.0.1:3000/**", "http://127.0.0.1:3001/**"):
            self.assertIn(f'"{url}"', urls)

    def test_studio_and_analytics_off_rest_unchanged(self):
        out = slots.patch_config(CONFIG, 1)
        self.assertRegex(out, r'(?s)"studio"\s*:\s*\{\s*"enabled"\s*:\s*false')
        self.assertRegex(out, r'(?s)\n  "analytics"\s*:\s*\{\s*"enabled"\s*:\s*false')
        # Everything else that was on stays on: same count of live "enabled": true, minus two.
        on = lambda t: len(re.findall(r'(?m)^\s*"enabled"\s*:\s*true', t))  # noqa: E731
        self.assertEqual(on(CONFIG) - 2, on(out))

    def test_comments_kept(self):
        out = slots.patch_config(CONFIG, 3)
        comments = lambda t: re.findall(r"(?m)^\s*//.*$", t)  # noqa: E731
        self.assertEqual(comments(CONFIG), comments(out))

    def test_no_project_id_refused(self):
        with self.assertRaises(ValueError):
            slots.patch_config('{ "api": { "port": 54321 } }', 1)


class PrepareAndEnv(unittest.TestCase):
    def test_prepare_mirrors_the_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "main"
            source = Path(tmp) / "copy"
            (source / "supabase" / "migrations").mkdir(parents=True)
            (source / "supabase" / "config.jsonc").write_text(CONFIG, encoding="utf-8")
            (source / "supabase" / "migrations" / "1_a.sql").write_text("select 1;", encoding="utf-8")
            dest = slots.prepare(2, source, main)
            self.assertTrue((dest / "migrations" / "1_a.sql").is_file())
            # A file gone from the source is gone from the slot on the next prepare.
            (source / "supabase" / "migrations" / "1_a.sql").unlink()
            (source / "supabase" / "migrations" / "2_b.sql").write_text("select 2;", encoding="utf-8")
            slots.prepare(2, source, main)
            self.assertEqual(["2_b.sql"], sorted(p.name for p in (dest / "migrations").iterdir()))
            self.assertIn('"HBS_slot2"', (dest / "config.jsonc").read_text(encoding="utf-8"))

    def test_env_lines(self):
        env = slots.env_lines(3, Path("E:/x"))
        self.assertEqual("3030", env["HBS_WEB_PORT"])
        self.assertEqual("3031", env["HBS_WEB_PORT_SELFHOSTED"])
        self.assertEqual("http://127.0.0.1:46324", env["HBS_MAILPIT_URL"])
        self.assertEqual("supabase_db_HBS_slot3", env["HBS_DB_CONTAINER"])
        self.assertTrue(env["HBS_SUPABASE_WORKDIR"].endswith("slot3"))

    def test_local_sql_follows_the_slot(self):
        # 2026-12-12: a slot run's docker exec went to the main database. project_id() names the
        # container, so it must read the slot's config when SUPABASE_WORKDIR is set.
        import os
        from unittest import mock
        import local_stack
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp)
            (main / "copy" / "supabase").mkdir(parents=True)
            (main / "copy" / "supabase" / "config.jsonc").write_text(CONFIG, encoding="utf-8")
            slots.prepare(2, main / "copy", main)
            with mock.patch.dict(os.environ, {"SUPABASE_WORKDIR": str(slots.slot_dir(2, main))}):
                self.assertEqual("HBS_slot2", local_stack.project_id())
            with mock.patch.dict(os.environ, {"SUPABASE_WORKDIR": str(main / "nowhere")}):
                with self.assertRaises(local_stack.CannotRun):
                    local_stack.project_id()
        with mock.patch.dict(os.environ, {"SUPABASE_WORKDIR": ""}):
            self.assertEqual("HorseBenchSuite", local_stack.project_id())

    def test_slots_live_in_the_main_folder_even_from_a_copy(self):
        # 2026-12-12: run from .agent-copies\<name>\, the slot was built inside the copy.
        with tempfile.TemporaryDirectory() as tmp:
            main = Path(tmp) / "repo"
            copy = main / ".agent-copies" / "jobs"
            (main / "mail").mkdir(parents=True)
            copy.mkdir(parents=True)
            self.assertEqual(main, slots.find_main(copy))
            self.assertEqual(main, slots.find_main(main))
        self.assertEqual(slots.find_main(ROOT), slots.MAIN)  # same rule for this checkout

    def test_bad_slot_refused(self):
        self.assertEqual(2, slots.main(["slots.py", "env", "5"]))
        self.assertEqual(2, slots.main(["slots.py", "env", "0"]))
        self.assertEqual(2, slots.main(["slots.py", "prepare", "1"]))


if __name__ == "__main__":
    unittest.main()
