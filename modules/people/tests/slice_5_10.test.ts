// Slice 5.10 (Derek, 2026-12-23; oversight/SPEC_DRAFT_5_10_people_screens.md): past the plan's
// people limit is saved and the admin sees "We'll contact you" in a yellow box; Cancel invite.
// Screen rules only; foundation decides (invite-user, foundation_set_person_status,
// foundation_plan_over_sentence). The turn-off warning (part G) is in turn_off.test.ts.
// Run: node --test modules/people/tests/slice_5_10.test.ts   (Node 24 runs .ts as is)
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  canCancelInvite,
  cancelAnswerWords,
  cancelInviteQuestion,
  inviteAnswerWords,
  turnOnOverPlanWords,
} from "../ui/permissionsRules.ts";

const OVER = "You now have 11 people; your plan covers 10. We'll contact you about your plan.";
const dana = { role: "owner", userId: "dana" };
const sam = (status: string) => ({ id: "sam", status });

test("Invite past the plan: sent, and the yellow box says so", () => {
  const a = inviteAnswerWords(200, { ok: true, user_id: "sam", email: "sam@grandriver.test", over_plan: OVER }, "Sam");
  assert.deepEqual(a, {
    ok: true,
    words: "Invite sent. Sam gets an email at sam@grandriver.test to set a password.",
    overPlan: "Sam is invited. You now have 11 people; your plan covers 10. We'll contact you about your plan.",
  });
});

test("Invite within the plan: no yellow box", () => {
  const a = inviteAnswerWords(200, { ok: true, user_id: "sam", email: "sam@grandriver.test" }, "Sam");
  assert.equal(a.ok, true);
  assert.equal(a.overPlan, undefined);
  assert.equal(inviteAnswerWords(200, { ok: true, email: "sam@grandriver.test", over_plan: "" }, "Sam").overPlan, undefined);
});

test("Turn back on: foundation's sentence, nothing within the plan, and a failed check is said", () => {
  assert.equal(turnOnOverPlanWords(OVER), OVER);
  assert.equal(turnOnOverPlanWords(null), null);
  assert.equal(turnOnOverPlanWords(""), null);
  assert.equal(
    turnOnOverPlanWords("unknown"),
    "We couldn't check your plan's people count. If you're past it, we'll contact you.",
  );
});

test("Cancel invite: an admin, on someone else, only while invited", () => {
  assert.equal(canCancelInvite(dana, sam("invited")), true);
  assert.equal(canCancelInvite(dana, sam("active")), false);
  assert.equal(canCancelInvite(dana, sam("disabled")), false);
  assert.equal(canCancelInvite({ role: "office", userId: "priya" }, sam("invited")), false);
  assert.equal(canCancelInvite({ role: "tech", userId: "marcus" }, sam("invited")), false);
  assert.equal(canCancelInvite(null, sam("invited")), false);
  assert.equal(canCancelInvite(dana, { id: "dana", status: "invited" }), false);
});

test("Cancel invite: the confirm box (spec words)", () => {
  assert.deepEqual(cancelInviteQuestion("Sam"), {
    title: "Cancel Sam's invite?",
    message: "The invite link stops working and you can invite the right email.",
  });
});

test("Cancel invite: what invite-user's answers show", () => {
  assert.deepEqual(cancelAnswerWords(200, { ok: true, cancelled: true, user_id: "sam" }, "Sam"), {
    ok: true,
    words: "Sam's invite is cancelled. You can invite the right email now.",
  });
  for (const [status, step, error] of [
    [404, "cancel", "That person isn't in this business."],
    [409, "cancel", "Only a person who is still invited can have the invite cancelled."],
    [409, "cancel", "Sam Lee has signed in. To change the email, contact us."],
    [409, "cancel", "Sam Lee already has work or records here, so the invite can't be cancelled. Turn them off instead."],
    [400, "input", "Choose the person whose invite to cancel."],
    [403, "caller", "Only an admin can invite people."],
    [502, "cancel", "The invite couldn't be cancelled."],
  ] as const) {
    assert.deepEqual(cancelAnswerWords(status, { ok: false, step, error }, "Sam"), { ok: false, words: error, refused: true });
  }
  // A 200 that isn't a cancel answer is never "cancelled"; a gateway answer is can't-reach.
  assert.equal(cancelAnswerWords(200, { ok: true, resent: true }, "Sam").ok, false);
  assert.equal(cancelAnswerWords(401, { message: "Missing authorization header" }, "Sam").refused, false);
});
