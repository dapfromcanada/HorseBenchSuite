// People's screen rules (modules/people/ui/peopleRules.ts).
// Run: node --test modules/people/tests/people_rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screens show for a database rule is word for word the
// migration's, so the screen and the database never say different things about the same value.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  alreadyHolds,
  archivedKind,
  canEdit,
  certBadge,
  certRow,
  certState,
  checkCert,
  checkCertField,
  checkKindName,
  DATABASE_MESSAGES,
  daysBetween,
  duplicateName,
  holdingSummary,
  isDatabaseMessage,
  isDay,
  kindBadge,
  matrixBadge,
  MESSAGES,
  personBadge,
  roleWords,
  showDay,
  todayIn,
  validOn,
  visiblePeople,
  type CertContext,
} from "../ui/peopleRules.ts";

const TODAY = "2026-12-05";
const plus = (n: number) => {
  const d = new Date(`${TODAY}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};

const migration = readFileSync(
  new URL("../db/migrations/20261207100000_people_phase1.sql", import.meta.url),
  "utf8",
).replaceAll("''", "'");

test("every fixed database message is word for word in the migration", () => {
  for (const m of DATABASE_MESSAGES) assert.ok(migration.includes(`'${m}'`), m);
});

test("the messages that name things match the migration's patterns", () => {
  assert.ok(migration.includes("'There's already a certification called %.'"));
  assert.ok(migration.includes("'% already has %. Change the dates on it instead.'"));
  assert.ok(migration.includes("'% is archived. Bring it back first.'"));
  assert.equal(duplicateName("Lockout/tagout"), "There's already a certification called Lockout/tagout.");
  assert.equal(alreadyHolds("Sofia Duarte", "Welding"), "Sofia Duarte already has Welding. Change the dates on it instead.");
  assert.equal(archivedKind("Lockout/tagout"), "Lockout/tagout is archived. Bring it back first.");
  for (const m of [duplicateName("X"), alreadyHolds("A B", "Y"), archivedKind("Z"), MESSAGES.needsName]) {
    assert.ok(isDatabaseMessage(m), m);
  }
  assert.ok(!isDatabaseMessage("permission denied for table person_certifications"));
});

test("days: real dates, gaps, today in a time zone, shown as Nov 30, 2026", () => {
  assert.ok(isDay("2026-12-31"));
  assert.ok(!isDay("2026-02-30"));
  assert.ok(!isDay("12/05/2026"));
  assert.ok(!isDay(""));
  assert.equal(daysBetween("2026-12-05", "2026-12-12"), 7);
  assert.equal(daysBetween("2026-12-12", "2026-12-05"), -7);
  assert.equal(showDay("2026-11-30"), "Nov 30, 2026");
  assert.equal(showDay(null), "");
  // 03:30 UTC on Dec 6 is still Dec 5 in Toronto, and already Dec 6 in UTC.
  const at = new Date("2026-12-06T03:30:00Z");
  assert.equal(todayIn("America/Toronto", at), "2026-12-05");
  assert.equal(todayIn("UTC", at), "2026-12-06");
});

test("status: the day of expiry is valid, the next is expired; before issue is not yet valid", () => {
  assert.equal(certState(plus(-1088), plus(7), TODAY), "soon"); // Tom's Lockout/tagout
  assert.equal(certState(plus(-1088), TODAY, TODAY), "soon");
  assert.equal(certState(plus(-1088), plus(-1), TODAY), "expired");
  assert.equal(certState(plus(-1125), plus(-30), TODAY), "expired"); // Mei's CNC lathe
  assert.equal(certState(plus(1), null, TODAY), "not_yet_valid");
  assert.equal(certState(plus(-10), null, TODAY), "valid"); // never expires
  assert.equal(certState(plus(-10), plus(30), TODAY), "soon"); // within 30 days
  assert.equal(certState(plus(-10), plus(31), TODAY), "valid");
  assert.ok(validOn(plus(-1088), plus(7), plus(7)));
  assert.ok(!validOn(plus(-1088), plus(7), plus(8)));
  assert.ok(!validOn(plus(-1088), plus(7), plus(-1089)));
});

// Expired is red ("danger"): GUI Standards §7, red means danger (audit finding #49).
test("badges: Valid / Expires in N days / Expired; matrix: Valid / Expires soon / Expired", () => {
  assert.deepEqual(certBadge(plus(-800), plus(300), TODAY), { tone: "done", label: "Valid" });
  assert.deepEqual(certBadge(plus(-1088), plus(7), TODAY), { tone: "todo", label: "Expires in 7 days" });
  assert.deepEqual(certBadge(plus(-1088), plus(1), TODAY), { tone: "todo", label: "Expires in 1 day" });
  assert.deepEqual(certBadge(plus(-1088), TODAY, TODAY), { tone: "todo", label: "Expires today" });
  assert.deepEqual(certBadge(plus(-1125), plus(-30), TODAY), { tone: "danger", label: "Expired" });
  assert.deepEqual(certBadge(plus(-5), null, TODAY), { tone: "done", label: "Valid" });
  assert.deepEqual(matrixBadge(plus(-1088), plus(7), TODAY), { tone: "todo", label: "Expires soon" });
  assert.deepEqual(matrixBadge(plus(-1125), plus(-30), TODAY), { tone: "danger", label: "Expired" });
  assert.deepEqual(matrixBadge(plus(-800), plus(300), TODAY), { tone: "done", label: "Valid" });
  assert.deepEqual(kindBadge(false), { tone: "done", label: "In use" });
  assert.deepEqual(kindBadge(true), { tone: "neutral", label: "Archived" });
});

test("the People list's count", () => {
  const tom = [
    { issuedOn: plus(-800), expiresOn: plus(300) },
    { issuedOn: plus(-1088), expiresOn: plus(7) },
  ];
  assert.equal(holdingSummary(tom, TODAY), "2 certifications, 1 expiring soon");
  assert.equal(holdingSummary([], TODAY), "No certifications");
  assert.equal(holdingSummary([{ issuedOn: plus(-1), expiresOn: null }], TODAY), "1 certification");
  assert.equal(
    holdingSummary([...tom, { issuedOn: plus(-1125), expiresOn: plus(-30) }], TODAY),
    "3 certifications, 1 expiring soon, 1 expired",
  );
});

const KINDS = [
  { id: "k-weld", name: "Welding", archived: false },
  { id: "k-lot", name: "Lockout/tagout", archived: true },
  { id: "k-fork", name: "Forklift", archived: false },
];
const SOFIA: CertContext = { personName: "Sofia Duarte", heldKindIds: ["k-weld"], kinds: KINDS };

test("the certification form: each rule's message", () => {
  const f = { kindId: "k-fork", issuedOn: "2026-12-01", expiresOn: "", note: "" };
  assert.deepEqual(checkCert(f, SOFIA), [], "a good row; blank expiry = never");
  assert.equal(checkCertField("kindId", { ...f, kindId: "" }, SOFIA), MESSAGES.needsKind);
  assert.equal(
    checkCertField("kindId", { ...f, kindId: "k-weld" }, SOFIA),
    "Sofia Duarte already has Welding. Change the dates on it instead.",
  );
  assert.equal(checkCertField("kindId", { ...f, kindId: "k-lot" }, SOFIA), "Lockout/tagout is archived. Bring it back first.");
  assert.equal(
    checkCertField("kindId", { ...f, kindId: "k-lot" }, { ...SOFIA, currentKindId: "k-lot" }),
    null,
    "a row already holding an archived kind can keep it",
  );
  assert.equal(checkCertField("issuedOn", { ...f, issuedOn: "" }, SOFIA), "Add the date it was issued.");
  assert.equal(checkCertField("issuedOn", { ...f, issuedOn: "2026-13-01" }, SOFIA), MESSAGES.badDate);
  assert.equal(
    checkCertField("expiresOn", { ...f, expiresOn: "2026-11-30" }, SOFIA),
    "The expiry date can't be before the issue date.",
  );
  assert.equal(checkCertField("expiresOn", { ...f, expiresOn: "2026-12-01" }, SOFIA), null, "same day is fine");
  assert.deepEqual(certRow({ kindId: "k-fork", issuedOn: " 2026-12-01 ", expiresOn: " ", note: "  " }), {
    kind_id: "k-fork",
    issued_on: "2026-12-01",
    expires_on: null,
    note: null,
  });
});

test("the kind form: a name, unique in any case", () => {
  assert.equal(checkKindName("  ", KINDS), "Add a name.");
  assert.equal(checkKindName(" lockout/TAGOUT ", KINDS), "There's already a certification called Lockout/tagout.");
  assert.equal(checkKindName("Crane", KINDS), null);
  assert.equal(checkKindName("welding", KINDS, "k-weld"), null, "its own name in other capitals");
});

test("who: admin and office change; a tech sees only themself; words never say owner", () => {
  assert.ok(canEdit("owner"));
  assert.ok(canEdit("office"));
  assert.ok(!canEdit("tech"));
  assert.ok(!canEdit(undefined));
  const people = [{ id: "a" }, { id: "b" }];
  assert.equal(visiblePeople(people, "office", "a").length, 2);
  assert.deepEqual(visiblePeople(people, "tech", "b"), [{ id: "b" }]);
  assert.equal(roleWords("owner"), "Admin");
  assert.deepEqual(personBadge("active"), { tone: "done", label: "Active" });
  assert.deepEqual(personBadge("disabled"), { tone: "todo", label: "Turned off" });
});
