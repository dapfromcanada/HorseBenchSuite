"""The known-answer runner (tests/known_answer/run.py), without a database.

- The address check: a non-local address stops the run with exit 3 BEFORE anything else runs
  (no `supabase status`, no reset, no step). So do a missing HBS_TEST_PASSWORD, a stack that
  isn't running, and a running stack whose own addresses aren't local.
- Exit codes: 0 all real and passed, 1 stubs (each named), 2 a step failed (named), 3 could not run.
- A stub's output broken on purpose: the run exits 2 and names the step (through main, --json
  and the printed table).
- Comparing on business values: an amount, a status, True vs 1 differ; key order doesn't
  matter; an id or a clock time in a result or an answer is refused.
- The stubs give exactly the stored answers, and a blocking check run as a stub is never PASS.

Run from the repo root:  python -m unittest discover -s tests/tools -v
"""

from __future__ import annotations

import contextlib
import dataclasses
import io
import json
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tests" / "known_answer"))
sys.path.insert(0, str(ROOT / "tools"))

import local_stack  # noqa: E402
import run  # noqa: E402
import steps  # noqa: E402
from local_stack import CannotRun  # noqa: E402


def touch_nothing() -> contextlib.ExitStack:
    """Every way the runner could touch the stack fails the test if called."""
    stack = contextlib.ExitStack()
    for target in ("supabase_status", "fresh_fake_shop", "quiet"):
        stack.enter_context(mock.patch.object(
            run, target, side_effect=AssertionError(f"{target} ran")))
    stack.enter_context(mock.patch.object(
        run.subprocess, "run", side_effect=AssertionError("a command ran")))
    stack.enter_context(mock.patch.object(
        steps, "call", side_effect=AssertionError("the API was called")))
    stack.enter_context(mock.patch.object(
        steps, "local_sql", side_effect=AssertionError("the database was queried")))
    return stack


def main_json(argv: list[str], **kw: object) -> tuple[int, dict]:
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = run.main([*argv, "--json"], **kw)  # type: ignore[arg-type]
    lines = [ln for ln in out.getvalue().splitlines() if ln.strip()]
    assert len(lines) == 1, f"--json must print one object, got {out.getvalue()!r}"
    return code, json.loads(lines[0])


def answer_of(step_id: str):  # noqa: ANN201
    return lambda ctx: run.load_expected(step_id)


class AddressCheckTests(unittest.TestCase):

    def setUp(self) -> None:
        env = {k: v for k, v in os.environ.items() if k != "SUPABASE_URL"}
        patcher = mock.patch.dict(os.environ, env, clear=True)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_non_local_address_exits_3_before_anything(self) -> None:
        for url in ("http://db.example.com:54321", "https://abc.supabase.co",
                    "http://10.0.0.5:54321", "http://127.0.0.1.example.com"):
            with self.subTest(url=url), touch_nothing():
                code, result = main_json(["--api-url", url])
                self.assertEqual((code, result["status"]), (3, "could_not_run"))
                self.assertIn("non-local", result["summary"])
                self.assertEqual(result["counts"]["checks"], 0)

    def test_non_local_supabase_url_setting_exits_3(self) -> None:
        with mock.patch.dict(os.environ, {"SUPABASE_URL": "https://abc.supabase.co"}), touch_nothing():
            code, result = main_json([])
        self.assertEqual(code, 3)
        self.assertIn("non-local", result["summary"])

    def test_local_addresses_pass_the_check(self) -> None:
        for url in ("http://127.0.0.1:54321", "http://localhost:54321"):
            run.check_address(url)

    def test_missing_password_exits_3_before_the_stack_is_asked(self) -> None:
        env = {k: v for k, v in os.environ.items() if k != "HBS_TEST_PASSWORD"}
        with mock.patch.dict(os.environ, env, clear=True), \
                mock.patch.object(local_stack, "read_env_file", return_value={}), touch_nothing():
            code, result = main_json([])
        self.assertEqual(code, 3)
        self.assertIn("HBS_TEST_PASSWORD", result["summary"])

    def test_stack_not_running_exits_3_before_any_reset(self) -> None:
        with touch_nothing(), \
                mock.patch.object(run, "test_password", return_value="x" * 12), \
                mock.patch.object(run, "supabase_status",
                                  side_effect=CannotRun("the local Supabase stack isn't running")):
            code, result = main_json([])
        self.assertEqual(code, 3)
        self.assertIn("isn't running", result["summary"])

    def test_stack_with_a_non_local_database_exits_3_before_any_reset(self) -> None:
        status = {"API_URL": "http://127.0.0.1:54321", "MAILPIT_URL": "http://127.0.0.1:54324",
                  "DB_URL": "postgresql://postgres:postgres@db.example.com:5432/postgres",
                  "ANON_KEY": "a", "SERVICE_ROLE_KEY": "s"}
        with touch_nothing(), \
                mock.patch.object(run, "test_password", return_value="x" * 12), \
                mock.patch.object(run, "supabase_status", return_value=status):
            code, result = main_json([])
        self.assertEqual(code, 3)
        self.assertIn("db.example.com", result["summary"])


class ExitCodeTests(unittest.TestCase):

    def outcome(self, version: str, status: str) -> run.Outcome:
        return run.Outcome(steps.Step("x", "X", lambda c: {}), version, status)

    def test_codes(self) -> None:
        self.assertEqual(run.exit_code([self.outcome("real", "PASS")] * 3), 0)
        self.assertEqual(run.exit_code([self.outcome("real", "PASS"),
                                        self.outcome("stub", "PASS (stub)")]), 1)
        self.assertEqual(run.exit_code([self.outcome("real", "PASS"),
                                        self.outcome("stub", "WARN (stub, not checked)")]), 1)
        self.assertEqual(run.exit_code([self.outcome("stub", "PASS (stub)"),
                                        self.outcome("real", "FAIL")]), 2)

    def test_unexpected_error_is_3(self) -> None:
        code, result = main_json([], prepare_fn=lambda _: (_ for _ in ()).throw(RuntimeError("boom")),
                                 restore_fn=lambda: None)
        self.assertEqual((code, result["status"]), (3, "could_not_run"))


class ChainTests(unittest.TestCase):
    """The whole chain through main(), with the real steps standing in (they need the stack)."""

    def chain(self, broken: dict[str, object] | None = None) -> list[steps.Step]:
        out = []
        for s in steps.STEPS:
            if s.real is not None and steps.version(s) == "real":
                s = dataclasses.replace(s, real=answer_of(s.id))
            if broken and s.id in broken:  # break whichever version runs
                which = "real" if s.real is not None and steps.version(s) == "real" else "stub"
                s = dataclasses.replace(s, **{which: broken[s.id]})  # type: ignore[arg-type]
            out.append(s)
        return out

    def run_main(self, chain: list[steps.Step], text: bool = False) -> tuple[int, dict | str]:
        restored: list[bool] = []
        kw = {"prepare_fn": lambda _: steps.Context(), "restore_fn": lambda: restored.append(True)}
        with mock.patch.object(steps, "STEPS", chain), \
                mock.patch.dict(os.environ, {k: v for k, v in os.environ.items()
                                             if k != "SUPABASE_URL"}, clear=True):
            if text:
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    code = run.main([], **kw)  # type: ignore[arg-type]
                result: dict | str = out.getvalue()
            else:
                code, result = main_json([], **kw)  # type: ignore[arg-type]
        self.assertEqual(restored, [True], "the closing reset must run")
        return code, result

    def test_phase_3_chain_is_all_real_and_exits_0(self) -> None:
        # Slice (h): 3, 4a, 4b, 4c real (overseer 2026-12-06). Parts split out of 5-7 into 5p, 6p,
        # 7p (SPEC.md 2026-12-07): 14 checks. Slice (j): 5, 6, 7 real. Slice (k): 5p, 6p, 7p and 8
        # real (the seed's invoice numbers, Derek 2026-12-09): every step real, nothing a stub.
        # Slice (o): step 10 "Ask", real from the start (ai's SPEC "Tests", 2026-12-12): 15 checks.
        # Phase 4 T2: step 8s "Suggest techs", real from the start (Derek 2026-12-18): 16 checks.
        # Phase 5 slice 5.1 step 4: step 7s "Receive: a tech's stock switch", real from the start: 17.
        # Slice 5.2: steps 11, 11a, 11b, Acme's lathe move, real from the start: 20 checks.
        # Slice 5.3: steps 12, 12a, 12b, the lathe move's field work, real from the start: 23 checks.
        # Slice 5.4: steps 13, 13a, 13b, 13c, the grinder move (planning), real from the start: 27 checks.
        # Slice 5.5: steps 14, 14a, 14b, 14c, Q-2031 for Acme (quotes), real from the start: 31 checks.
        # Slice 5.6: steps 14d, 14e, 14f, Q-2031's job billed in steps, real from the start: 34 checks.
        # Slice 5.7: step 14g, the to-buy list, real from the start: 35 checks.
        # Slices 5.8 to 5.10: steps 15, 16, 17 (shelf, names and overlap, past the plan), real: 38 checks.
        # Slice 6.3: step 18, the Pump cart PC-1 order (manufacturing), real from the start: 39 checks.
        # Slice 6.1: step 19, the manuals torque question (manuals and ai), real from the start: 40 checks.
        code, result = self.run_main(self.chain())
        assert isinstance(result, dict)
        self.assertEqual((code, result["status"]), (0, "pass"))
        self.assertEqual(result["counts"], {"checks": 40, "failed": 0, "real": 40, "stub": 0})
        self.assertEqual(result["summary"], "40 checks, 0 failed; 40 real, 0 stub; exit 0 (all real)")
        self.assertEqual(result["warnings"], [])
        by_step = {s["step"]: s["result"] for s in result["steps"]}
        self.assertEqual(by_step["4a"], "PASS")
        self.assertEqual(by_step["4b"], "PASS")
        self.assertEqual(by_step["3"], "PASS")
        self.assertEqual(by_step["1"], "PASS")

    def test_broken_stub_exits_2_and_names_the_step(self) -> None:
        def broken_invoice(ctx: steps.Context) -> dict:
            out = steps.stub_invoice(ctx)
            out["total"] += 1  # one cent off, on purpose
            return out

        code, result = self.run_main(self.chain({"8": broken_invoice}))
        assert isinstance(result, dict)
        self.assertEqual((code, result["status"]), (2, "fail"))
        self.assertEqual(len(result["problems"]), 1)
        self.assertTrue(result["problems"][0].startswith("8 Invoice: total: expected 54975, got 54976"),
                        result["problems"])
        code, text = self.run_main(self.chain({"8": broken_invoice}), text=True)
        self.assertEqual(code, 2)
        self.assertRegex(str(text), r"(?m)^8  Invoice\s+FAIL$")
        self.assertIn("exit 2 (failed)", str(text))

    def test_a_blocking_step_that_lets_through_is_a_failure(self) -> None:
        def lets_jordan_through(ctx: steps.Context) -> dict:
            return {"blocked": False, "status": "scheduled", "assigned_to": "Jordan Price",
                    "day": "today+2"}

        code, result = self.run_main(self.chain({"4a": lets_jordan_through}))
        assert isinstance(result, dict)
        self.assertEqual(code, 2)
        self.assertTrue(result["problems"][0].startswith("4a Schedule: no certs:"))

    def test_a_step_that_crashes_fails_by_name(self) -> None:
        def crash(ctx: steps.Context) -> dict:
            raise steps.StepFailed("the job type isn't there")

        code, result = self.run_main(self.chain({"3": crash}))
        assert isinstance(result, dict)
        self.assertEqual(code, 2)
        self.assertIn("3 Create a job: StepFailed: the job type isn't there", result["problems"][0])


class CompareTests(unittest.TestCase):

    def test_business_values_differ(self) -> None:
        self.assertEqual(run.differences({"total": 54975}, {"total": 54975}), [])
        self.assertEqual(run.differences({"a": 1, "b": "x"}, {"b": "x", "a": 1}), [])
        self.assertEqual(run.differences({"status": "open"}, {"status": "done"}),
                         ['status: expected "open", got "done"'])
        self.assertEqual(run.differences({"ok": True}, {"ok": 1}), ["ok: expected true, got 1"])
        self.assertEqual(run.differences({"a": 1}, {"a": 1, "id": 2}), ["id: not expected"])
        self.assertEqual(run.differences({"a": 1, "b": 2}, {"a": 1}), ["b: missing"])
        self.assertEqual(run.differences({"l": ["x", "y"]}, {"l": ["y", "x"]}),
                         ['l[0]: expected "x", got "y"', 'l[1]: expected "y", got "x"'])

    def test_ids_and_clock_times_are_refused(self) -> None:
        self.assertEqual(run.not_business_values(
            {"client": "d1000000-0000-4000-8000-000000000000"}), ["client"])
        self.assertEqual(run.not_business_values({"at": ["2026-12-05T10:00:00Z"]}), ["at[0]"])
        self.assertEqual(run.not_business_values({"day": "2026-12-07"}), ["day"])
        self.assertEqual(run.not_business_values(
            {"day": "today+2", "phone": "519-555-0100", "tax": "123456789RT0001"}), [])
        problems = run.compare("2", {"signed_in": True, "client": ["Grand River Machine & Repair"],
                                     "role": "office", "client_id": "d1000000-0000-4000-8000-000000000000"})
        self.assertTrue(any("not a business value" in p for p in problems), problems)

    def test_stored_answers_hold_only_business_values(self) -> None:
        for path in sorted(run.EXPECTED.glob("*.json")):
            with self.subTest(file=path.name):
                data = json.loads(path.read_text(encoding="utf-8"))
                self.assertEqual(data["step"], path.stem)
                self.assertEqual(run.not_business_values(data["answer"]), [])
        self.assertEqual(sorted(p.stem for p in run.EXPECTED.glob("*.json")),
                         sorted(s.id for s in steps.STEPS), "one answer per step")

    def test_stubs_give_the_stored_answers(self) -> None:
        ctx = steps.Context()
        with mock.patch.object(steps, "call", side_effect=AssertionError("a stub called the API")):
            for s in steps.STEPS:
                if steps.version(s) == "stub":
                    with self.subTest(step=s.id):
                        o = run.run_step(s, ctx)
                        self.assertFalse(o.failed, o.problem)
                        self.assertEqual(o.status, "WARN (stub, not checked)" if s.blocking
                                         else "PASS (stub)")

    def test_parts_split_kept_every_answer(self) -> None:
        # SPEC.md 2026-12-07: parts moved from 5-7 into 5p-7p; no expected answer changed.
        # Each pair together still gives the answer the step held before the split.
        before = {
            "5": {"status": "checked_out", "parts_allocated": {"SK-220": 1, "HYD-OIL-46": 4},
                  "stock_change": {"SK-220": -1, "HYD-OIL-46": -4}},
            "6": {"saved_on_device": True, "labour_h": "3.5",
                  "parts_used": {"SK-220": 1, "HYD-OIL-46": 4}, "photos": 1,
                  "notes": ["Replaced shaft seal, pressure tested OK"], "synced": False},
            "7": {"status": "done", "labour_h": "3.5", "parts_used": {"SK-220": 1, "HYD-OIL-46": 4},
                  "photos": 1, "notes": ["Replaced shaft seal, pressure tested OK"]},
        }
        for n, whole in before.items():
            with self.subTest(step=n):
                main_, parts = run.load_expected(n), run.load_expected(n + "p")
                self.assertEqual({**main_, **parts}, whole)
                self.assertFalse({"parts_allocated", "stock_change", "parts_used"} & set(main_),
                                 "parts belong to the p step")
        ids = [s.id for s in steps.STEPS]
        # 7s (slice 5.1 step 4) follows 7p and isn't part of the split: stop at 7p.
        self.assertEqual(ids[ids.index("5"):ids.index("7p") + 1], ["5", "5p", "6", "6p", "7", "7p"])

    def test_invoice_rounds_half_up(self) -> None:
        self.assertEqual(steps.cents(steps.Decimal("6324.5")), 6325)
        self.assertEqual(steps.cents(steps.Decimal("6324.49")), 6324)

    def test_phase_3_uses_every_step_real(self) -> None:
        # Slice (j): 5, 6, 7 real. Slice (k): the parts halves (inventory) and the invoice (money).
        # Slice (o): 10, Ask (ai). Phase 4 T2: 8s, Suggest techs (ai and scheduling).
        # Phase 5 slice 5.1 step 4: 7s, a tech's stock switch (foundation and inventory).
        # Slice 5.2: 11, 11a, 11b, Acme's lathe move (jobs and scheduling). Slice 5.3: 12, 12a, 12b,
        # the lathe move's field work (jobs, inventory and money). Slice 5.4: 13, 13a, 13b, 13c, the
        # grinder move (customers, jobs, scheduling and money). Slice 5.5: 14, 14a, 14b, 14c, Q-2031 for Acme
        # (foundation, money and jobs). Slice 5.6: 14d, 14e, 14f, Q-2031's job billed in steps (money and jobs).
        # Slice 5.7: 14g, the to-buy list (inventory and jobs). Slices 5.8 to 5.10: 15, 16, 17. Slice 6.3:
        # 18, the Pump cart PC-1 order (manufacturing and inventory). Slice 6.1: 19, the manuals torque question.
        self.assertEqual(sorted(k for k, v in steps.USE.items() if v == "real"),
                         ["1", "10", "11", "11a", "11b", "12", "12a", "12b", "13", "13a", "13b", "13c", "14", "14a", "14b", "14c", "14d", "14e", "14f", "14g", "15", "16", "17", "18", "19", "2", "3", "4a", "4b", "4c", "5", "5p", "6", "6p",
                          "7", "7p", "7s", "8", "8s", "9"])
        self.assertEqual(set(steps.USE), {s.id for s in steps.STEPS})


if __name__ == "__main__":
    unittest.main()
