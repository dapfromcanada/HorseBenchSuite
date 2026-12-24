// Outside audit D5 (Derek, 2026-12-24): other people's certifications are personal ("HR and boss").
// An admin and people with the certifications permission see them; everyone sees their own. The
// screens must say so, never "No certifications" about someone whose certifications are hidden.
// Run: node --test modules/people/tests/cert_reads.test.ts   (Node 24 runs .ts as is)
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  canReadCertsOf,
  certSummary,
  hiddenCertsMessage,
  holdersCell,
  holdersHead,
  holdersWords,
  noProblemsMessage,
} from "../ui/peopleRules.ts";

const priya = { userId: "priya" };
const rows = [{ issuedOn: "2026-01-01", expiresOn: null }];

test("who sees whose certifications: the permission, or your own", () => {
  assert.equal(canReadCertsOf(priya, "tom", true), true);
  assert.equal(canReadCertsOf(priya, "tom", false), false);
  assert.equal(canReadCertsOf(priya, "priya", false), true);
  assert.equal(canReadCertsOf(null, "tom", true), false);
});

test("hidden certifications are never counted as none", () => {
  assert.equal(certSummary(true, rows, "2026-12-24"), "1 certification");
  assert.equal(certSummary(true, [], "2026-12-24"), "No certifications");
  assert.equal(certSummary(false, [], "2026-12-24"), "Not shown");
});

test("a hidden person's page says why, and who can change it", () => {
  assert.equal(
    hiddenCertsMessage("Tom Kowalczyk"),
    "You can't see Tom Kowalczyk's certifications. Ask an admin to turn it on for you.",
  );
});

test("the matrix filter speaks only for the people shown", () => {
  assert.equal(noProblemsMessage(true), "No one has an expired or expiring certification.");
  assert.equal(noProblemsMessage(false), "You have no expired or expiring certification.");
});

test("Certification types: without the permission you get your own answer, not a count", () => {
  assert.equal(holdersHead("office", false), "You hold it (valid today)");
  assert.equal(holdersCell("office", 0, false), "No");
  assert.equal(holdersWords("office", 0, false), "You don't hold it today");
  assert.equal(holdersHead("tech", true), "People holding it (valid today)");
  assert.equal(holdersCell("tech", 4, true), "4");
  assert.equal(holdersWords("tech", 4, true), "4 holding it (valid today)");
});
