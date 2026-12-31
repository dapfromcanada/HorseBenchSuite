// Second exploratory pass (2026-12-31) #7: Change role with the current role still chosen saves
// nothing and says so. The box itself is checked in a browser: tests/e2e/people-change-role.spec.ts.
// Run: node --test modules/people/tests/change_role.test.ts   (Node 24 runs .ts as is)
import assert from "node:assert/strict";
import { test } from "node:test";
import { roleProblem } from "../ui/permissionsRules.ts";

test("#7: the current role, or no role, is not a change", () => {
  for (const role of ["tech", "office", "owner"]) {
    assert.equal(roleProblem(role, role), "Pick a different role.");
    assert.equal(roleProblem(role, ""), "Pick a different role.");
  }
});

test("#7: any other role is a change", () => {
  assert.equal(roleProblem("tech", "office"), null);
  assert.equal(roleProblem("tech", "owner"), null);
  assert.equal(roleProblem("owner", "tech"), null);
});
