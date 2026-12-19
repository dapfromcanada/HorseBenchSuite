// Phase 5 slice 5.1 step 2, part 2 (Derek, 2026-12-19; SPEC "Phase 5, slice 5.1": Person page
// actions): Change role, Turn off, Turn back on, Send invite again. Admin only. Screen rules only;
// foundation's functions decide (foundation_set_person_role, foundation_set_person_status,
// invite-user with resend).
// Run: node --test modules/people/tests/person_actions.test.ts   (Node 24 runs .ts as is)
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  isActionMessage,
  personActions,
  resendAnswerWords,
  roleSavedWords,
  statusSavedWords,
  turnOffMessage,
} from "../ui/permissionsRules.ts";
import { inviteAnswerWords } from "../ui/permissionsRules.ts";

const dana = { role: "owner", userId: "dana" };
const tom = (status: string) => ({ id: "tom", fullName: "Tom Kowalczyk", role: "tech", status });

test("Person page actions: admin only, never on your own page", () => {
  assert.deepEqual(personActions({ role: "office", userId: "priya" }, tom("active")), []);
  assert.deepEqual(personActions({ role: "tech", userId: "marcus" }, tom("active")), []);
  assert.deepEqual(personActions(null, tom("active")), []);
  assert.deepEqual(personActions(dana, { id: "dana", fullName: "Dana Whitfield", role: "owner", status: "active" }), []);
});

test("Person page actions: which ones, by the person's status", () => {
  assert.deepEqual(personActions(dana, tom("active")), ["role", "off"]);
  assert.deepEqual(personActions(dana, tom("invited")), ["role", "resend", "off"]);
  assert.deepEqual(personActions(dana, tom("disabled")), ["role", "on"]);
});

test("Person page actions: what each says after it's done", () => {
  assert.equal(roleSavedWords("Tom Kowalczyk", "office"), "Saved. Tom Kowalczyk is now Office.");
  assert.equal(roleSavedWords("Tom Kowalczyk", "owner"), "Saved. Tom Kowalczyk is now Admin.");
  assert.equal(statusSavedWords("Tom Kowalczyk", "disabled"), "Tom Kowalczyk is turned off. They can't sign in.");
  assert.equal(statusSavedWords("Tom Kowalczyk", "active"), "Tom Kowalczyk is turned back on.");
  assert.equal(
    statusSavedWords("Tom Kowalczyk", "invited"),
    "Tom Kowalczyk is turned back on. They haven't set a password yet: send the invite again if they need it.",
  );
  assert.equal(
    turnOffMessage("Tom Kowalczyk"),
    "Tom Kowalczyk can't sign in until an admin turns them back on. Nothing is deleted. Work scheduled for them shows as a problem.",
  );
});

test("Send invite again: what invite-user's answers show", () => {
  assert.deepEqual(resendAnswerWords(200, { ok: true, resent: true, email: "tom@grandriver.test", how: "invite" }, "Tom Kowalczyk"), {
    ok: true,
    words: "Invite sent again. Tom Kowalczyk gets a new email at tom@grandriver.test.",
  });
  assert.equal(resendAnswerWords(200, { ok: true, resent: true, email: "tom@grandriver.test", how: "recovery" }, "Tom").ok, true);
  for (const [status, error] of [
    [409, "Only a person who is still invited can get the invite again."],
    [429, "An invite was just sent. Wait a minute, then try again."],
    [404, "That person isn't in this business."],
    [502, "The invite couldn't be sent again."],
  ] as const) {
    assert.deepEqual(resendAnswerWords(status, { ok: false, step: "resend", error }, "Tom"), { ok: false, words: error, refused: true });
  }
  // A 200 that isn't a resend answer is never "sent".
  assert.equal(resendAnswerWords(200, { ok: true, user_id: "x" }, "Tom").ok, false);
  assert.equal(resendAnswerWords(401, { message: "Missing authorization header" }, "Tom").refused, false);
});

test("Invite person: the plan's people limit is shown as it comes", () => {
  assert.deepEqual(
    inviteAnswerWords(409, { ok: false, step: "limit", error: "Your plan allows 10 people. Contact us to add more." }, "Sam"),
    { ok: false, words: "Your plan allows 10 people. Contact us to add more.", refused: true },
  );
  assert.deepEqual(
    inviteAnswerWords(502, { ok: false, step: "limit", error: "The invite couldn't be sent (checking the plan's limit)." }, "Sam"),
    { ok: false, words: "The invite couldn't be sent (checking the plan's limit).", refused: true },
  );
});

test("Person page actions: foundation's refusals are shown word for word", () => {
  for (const m of [
    "Only an admin can change this.",
    "That person isn't in this business.",
    "There is no such role.",
    "There is no such status.",
    "This business needs at least one admin.",
    "Your plan allows 10 people. Contact us to add more.",
    "Your plan allows 1 person. Contact us to add more.",
  ]) {
    assert.equal(isActionMessage(m), true, m);
  }
  assert.equal(isActionMessage("Your plan allows lots. Contact us."), false);
  assert.equal(isActionMessage("permission denied for function foundation_set_person_role"), false);
});
