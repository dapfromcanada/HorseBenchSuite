// Phase 5 slice 5.10 part G (Derek, 2026-12-23, "Approve all three"; SPEC "slice 5.10"): the
// Turn off box names the person's work orders that aren't done or cancelled, as supervisor or
// crew, and still lets the admin go ahead. Nothing open: the box as today.
// Run: node --test modules/people/tests/turn_off.test.ts   (Node 24 runs .ts as is)
import { test } from "node:test";
import assert from "node:assert/strict";
import { countOpenWorkOrders, turnOffMessage, turnOffWarning } from "../ui/permissionsRules.ts";

const today =
  "Tom Kowalczyk can't sign in until an admin turns them back on. Nothing is deleted. Work scheduled for them shows as a problem.";

test("Turn off: nothing open, the box is as today", () => {
  assert.equal(turnOffWarning("Tom Kowalczyk", 0), today);
  assert.equal(turnOffMessage("Tom Kowalczyk"), today);
});

test("Turn off: open work orders are named, as in the spec", () => {
  assert.equal(
    turnOffWarning("Sam", 3),
    "Sam is on 3 work orders that aren't done. They'll show as problems until someone else is put on them. Turn Sam off?",
  );
  assert.equal(
    turnOffWarning("Sam", 1),
    "Sam is on 1 work order that isn't done. It'll show as a problem until someone else is put on it. Turn Sam off?",
  );
});

test("Turn off: the work orders couldn't be checked, so it says so instead of the plain box", () => {
  assert.equal(
    turnOffWarning("Sam", null),
    "We couldn't check Sam's work orders. Any that aren't done will show as problems. Turn Sam off?",
  );
});

test("Turn off: counts work orders not done or cancelled, as supervisor or crew, once each", () => {
  const rows = [
    { work_order_id: "a", status: "open", supervisor_id: "sam", crew_ids: [] },
    { work_order_id: "b", status: "scheduled", supervisor_id: "dana", crew_ids: ["sam", "tom"] },
    { work_order_id: "c", status: "done", supervisor_id: "sam", crew_ids: [] },
    { work_order_id: "d", status: "cancelled", supervisor_id: null, crew_ids: ["sam"] },
    { work_order_id: "e", status: "open", supervisor_id: "tom", crew_ids: ["marcus"] },
    { work_order_id: "a", status: "open", supervisor_id: "sam", crew_ids: ["sam"] },
    { work_order_id: "f", status: "scheduled", supervisor_id: null, crew_ids: null },
  ];
  assert.equal(countOpenWorkOrders(rows, "sam"), 2);
  assert.equal(countOpenWorkOrders(rows, "marcus"), 1);
  assert.equal(countOpenWorkOrders(rows, "nobody"), 0);
  assert.equal(countOpenWorkOrders([], "sam"), 0);
});
