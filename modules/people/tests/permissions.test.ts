// Phase 5 slice 5.1 step 2 (Derek, 2026-12-19; SPEC "Phase 5, slice 5.1: roles and switches"):
// the Person page's Permissions tab, Invite person, and the certification buttons following the
// `certifications` permission. Screen rules only (no React, no database).
// Run: node --test modules/people/tests/permissions.test.ts   (Node 24 runs .ts as is)
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  canInvite,
  canSetPermissions,
  choiceFromValue,
  inviteAnswerWords,
  inviteProblems,
  isPermissionMessage,
  permDefaultLabel,
  permNote,
  permSavedWords,
  permValue,
  type PermRow,
} from "../ui/permissionsRules.ts";
import { canChangeCertsOf } from "../ui/peopleRules.ts";

const row = (over: Partial<PermRow> = {}): PermRow => ({
  permission: "stock",
  label: "Receive stock, count stock, put parts on any job",
  roleDefault: false,
  choice: null,
  allowed: false,
  changeable: true,
  reason: null,
  ...over,
});

test("Permissions tab: only an admin changes it; office and tech read it", () => {
  assert.equal(canSetPermissions("owner"), true);
  assert.equal(canSetPermissions("office"), false);
  assert.equal(canSetPermissions("tech"), false);
  assert.equal(canSetPermissions(null), false);
});

test("Permissions tab: three choices, Default showing on or off", () => {
  assert.equal(permDefaultLabel(row({ roleDefault: false })), "Default (off)");
  assert.equal(permDefaultLabel(row({ roleDefault: true })), "Default (on)");
  assert.equal(permValue(row({ choice: null })), "");
  assert.equal(permValue(row({ choice: true })), "on");
  assert.equal(permValue(row({ choice: false })), "off");
  assert.equal(choiceFromValue(""), null);
  assert.equal(choiceFromValue("on"), true);
  assert.equal(choiceFromValue("off"), false);
});

test("Permissions tab: the note says what the person can do now", () => {
  assert.equal(permNote(row({ allowed: true }), "Sam"), "Sam can do this now.");
  assert.equal(permNote(row({ allowed: false }), "Sam"), "Sam can't do this now.");
  assert.equal(
    permNote(row({ changeable: false, allowed: true, reason: "An admin always has every permission." }), "Dana"),
    "An admin always has every permission.",
  );
});

test("Permissions tab: saving says what changed, as in the spec", () => {
  assert.equal(permSavedWords("Sam", row({ permission: "stock" }), true), "Saved. Sam can now receive stock.");
  assert.equal(permSavedWords("Sam", row({ permission: "stock" }), false), "Saved. Sam can't receive stock now.");
  assert.equal(
    permSavedWords("Priya", row({ permission: "certifications" }), false),
    "Saved. Priya can't record other people's certifications now.",
  );
  // A permission the screen has no words for yet (a later slice): the label, never nothing.
  assert.equal(
    permSavedWords("Sam", row({ permission: "buy", label: "Buy parts" }), true),
    "Saved. Sam can now: Buy parts.",
  );
});

test("Permissions tab: foundation's refusals are shown as they come", () => {
  assert.equal(isPermissionMessage("Only an admin can change this."), true);
  assert.equal(isPermissionMessage("An admin always has every permission."), true);
  assert.equal(isPermissionMessage("That person isn't in this business."), true);
  assert.equal(isPermissionMessage("There is no such permission."), true);
  assert.equal(isPermissionMessage("Only an admin or the office can see other people's permissions."), true);
  assert.equal(isPermissionMessage("relation does not exist"), false);
});

test("Invite person: admin only", () => {
  assert.equal(canInvite("owner"), true);
  assert.equal(canInvite("office"), false);
  assert.equal(canInvite("tech"), false);
  assert.equal(canInvite(undefined), false);
});

test("Invite person: checks the form with invite-user's own words", () => {
  assert.deepEqual(inviteProblems({ fullName: "Sam Fox", email: "sam@grandriver.test", role: "tech" }), {});
  assert.deepEqual(inviteProblems({ fullName: "  ", email: "sam", role: "" }), {
    fullName: "Enter the person's full name.",
    email: "Enter a valid email address.",
    role: "Choose a role: Admin, Office or Tech.",
  });
  assert.deepEqual(inviteProblems({ fullName: "Sam", email: "sam@grandriver.test", role: "boss" }), {
    role: "Choose a role: Admin, Office or Tech.",
  });
});

test("Invite person: what each answer from invite-user shows", () => {
  assert.deepEqual(inviteAnswerWords(200, { ok: true, email: "sam@grandriver.test" }, "Sam Fox"), {
    ok: true,
    words: "Invite sent. Sam Fox gets an email at sam@grandriver.test to set a password.",
  });
  // The plan's people limit (foundation's words, passed through as they come).
  assert.deepEqual(
    inviteAnswerWords(409, { ok: false, step: "limit", error: "Your plan allows 10 people. Contact us to add more." }, "Sam"),
    { ok: false, words: "Your plan allows 10 people. Contact us to add more.", refused: true },
  );
  assert.deepEqual(
    inviteAnswerWords(409, { ok: false, step: "auth_invite", error: "This email can't be invited. Contact HorseBenchSuite if this is wrong." }, "Sam"),
    { ok: false, words: "This email can't be invited. Contact HorseBenchSuite if this is wrong.", refused: true },
  );
  assert.deepEqual(inviteAnswerWords(403, { ok: false, step: "caller", error: "Only an admin can invite people." }, "Sam"), {
    ok: false,
    words: "Only an admin can invite people.",
    refused: true,
  });
  // No answer we understand (the gateway's own words, a crash, no body): never "sent".
  assert.equal(inviteAnswerWords(401, { message: "Missing authorization header" }, "Sam").ok, false);
  assert.equal(inviteAnswerWords(401, { message: "Missing authorization header" }, "Sam").refused, false);
  assert.equal(inviteAnswerWords(200, null, "Sam").ok, false);
  assert.equal(inviteAnswerWords(500, { ok: false }, "Sam").refused, false);
});

test("Certification buttons follow the certifications permission", () => {
  const people = [
    { id: "dana", role: "owner", status: "active" },
    { id: "priya", role: "office", status: "active" },
    { id: "tom", role: "tech", status: "active" },
  ];
  const priya = { role: "office", userId: "priya" };
  assert.equal(canChangeCertsOf(priya, "tom", people), true, "no switch given: as before");
  assert.equal(canChangeCertsOf(priya, "tom", people, true), true);
  assert.equal(canChangeCertsOf(priya, "tom", people, false), false, "office switched off: no buttons");
  assert.equal(canChangeCertsOf({ role: "tech", userId: "tom" }, "dana", people, true), true, "tech switched on");
  assert.equal(canChangeCertsOf({ role: "tech", userId: "tom" }, "tom", people, true), false, "never on their own page");
  assert.equal(canChangeCertsOf({ role: "owner", userId: "dana" }, "tom", people, true), true);
});
