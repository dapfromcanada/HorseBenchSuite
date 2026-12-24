// Phase 4 wording fixes (Derek, DECISIONS 2026-12-18, X9; explore pass 2, "Confusing words" 6 and 7).
// Run: node --test modules/people/tests/own_page.test.ts   (Node 24 runs .ts as is)
//
// 6. Your own person page offers no Add certification / Change / Delete: the database refuses them
//    ("You can't enter your own certification..."), except for an admin, who may at any time
//    (Derek, 2026-12-24, audit D9: "Admin is god"; before, only a solo shop's admin).
// 7. A tech reads only their own certifications (C3), so the Certification types list can't count
//    the shop's holders for them: it says whether they hold it instead.

import assert from "node:assert/strict";
import { test } from "node:test";
import { canChangeCertsOf, holdersCell, holdersHead, holdersWords } from "../ui/peopleRules.ts";

const DANA = "d1000000-0000-4000-8000-000000000001";
const PRIYA = "d1000000-0000-4000-8000-000000000002";
const TOM = "d1000000-0000-4000-8000-000000000005";
const grandRiver = [
  { id: DANA, role: "owner", status: "active" },
  { id: PRIYA, role: "office", status: "active" },
  { id: TOM, role: "tech", status: "active" },
];

test("Dana (admin) gets the certification buttons on their own page, whoever else is active", () => {
  assert.equal(canChangeCertsOf({ role: "owner", userId: DANA }, DANA, grandRiver), true);
  assert.equal(canChangeCertsOf({ role: "owner", userId: DANA }, DANA, grandRiver, true), true);
});

test("Priya (office) gets no certification buttons on her own page", () => {
  assert.equal(canChangeCertsOf({ role: "office", userId: PRIYA }, PRIYA, grandRiver), false);
});

test("Dana and Priya still get them on someone else's page", () => {
  assert.equal(canChangeCertsOf({ role: "owner", userId: DANA }, TOM, grandRiver), true);
  assert.equal(canChangeCertsOf({ role: "office", userId: PRIYA }, DANA, grandRiver), true);
});

test("a tech gets them nowhere, not even on their own page", () => {
  assert.equal(canChangeCertsOf({ role: "tech", userId: TOM }, TOM, grandRiver), false);
  assert.equal(canChangeCertsOf(null, TOM, grandRiver), false);
});

test("a solo shop's admin gets them on their own page (disabled people don't count)", () => {
  const solo = [
    { id: "s1", role: "owner", status: "active" },
    { id: "s2", role: "tech", status: "disabled" },
    { id: "s3", role: "tech", status: "invited" },
  ];
  assert.equal(canChangeCertsOf({ role: "owner", userId: "s1" }, "s1", solo), true);
});

test("an office person alone in a business still can't certify themself (only an admin may)", () => {
  const alone = [{ id: "o1", role: "office", status: "active" }];
  assert.equal(canChangeCertsOf({ role: "office", userId: "o1" }, "o1", alone), false);
});

test("Certification types: admin and office see the shop's count of holders", () => {
  assert.equal(holdersHead("owner"), "People holding it (valid today)");
  assert.equal(holdersHead("office"), "People holding it (valid today)");
  assert.equal(holdersWords("office", 3), "3 holding it (valid today)");
  assert.equal(holdersWords("office", 0), "0 holding it (valid today)");
});

test("Certification types: a tech sees whether they hold it, not a shop-wide-looking number", () => {
  assert.equal(holdersHead("tech"), "You hold it (valid today)");
  assert.equal(holdersWords("tech", 1), "You hold it (valid today)");
  assert.equal(holdersWords("tech", 0), "You don't hold it today");
  assert.equal(holdersCell("tech", 1), "Yes");
  assert.equal(holdersCell("tech", 0), "No");
  assert.equal(holdersCell("office", 4), "4");
});
