// Suggest techs: the panel's words and checks (modules/ai/ui/suggestRules.ts).
// Run: node --test modules/ai/tests/suggestRules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the panel knows is written word for word in the service or
// the database, so they can never say different things.

import assert from "node:assert/strict";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { test } from "node:test";
import {
  approveAllQuestion,
  approveAllResult,
  canSuggest,
  hhmm,
  isSuggestMessage,
  readSuggestReply,
  SUGGEST_MESSAGES,
  suggestionBadge,
} from "../ui/suggestRules.ts";

const here = new URL(".", import.meta.url);
const service = ["ask.py", "suggest.py"].map((f) => readFileSync(new URL(`../service/hbs_ai/${f}`, here), "utf8")).join("\n");
const modules = new URL("../../", here);
const migrations = readdirSync(modules)
  .filter((m) => existsSync(new URL(`${m}/db/migrations/`, modules)))
  .flatMap((m) => readdirSync(new URL(`${m}/db/migrations/`, modules))
    .map((f) => readFileSync(new URL(`${m}/db/migrations/${f}`, modules), "utf8")))
  .join("\n")
  .replaceAll("''", "'");

test("every message is the service's or a database's, word for word", () => {
  for (const [name, text] of Object.entries(SUGGEST_MESSAGES)) {
    if (name === "offline") continue; // the Ask page's words (ai SPEC "Screens")
    assert.ok(service.includes(`"${text}"`) || migrations.includes(text), `${name}: ${text}`);
  }
});

test("the SPEC's approve-all words", () => {
  assert.equal(approveAllQuestion(12), "Schedule all 12?");
  assert.equal(approveAllResult(10, 2), "10 scheduled. 2 were out of date and were left for you to check.");
  assert.equal(approveAllResult(3, 1), "3 scheduled. 1 was out of date and was left for you to check.");
  assert.equal(approveAllResult(4, 0), "4 scheduled.");
});

test("badges: colour, icon and word for every status", () => {
  assert.deepEqual(suggestionBadge("approved"), { tone: "done", label: "Approved" });
  assert.deepEqual(suggestionBadge("stale"), { tone: "danger", label: "Out of date" });
  assert.deepEqual(suggestionBadge("skipped"), { tone: "neutral", label: "Skipped" });
  assert.deepEqual(suggestionBadge("proposed"), { tone: "todo", label: "Suggested" });
});

test("who sees the button: admin and office with AI on; techs never", () => {
  assert.equal(canSuggest("owner", true), true);
  assert.equal(canSuggest("office", true), true);
  assert.equal(canSuggest("tech", true), false);
  assert.equal(canSuggest("owner", false), false);
});

test("times", () => {
  assert.equal(hhmm("08:00:00"), "08:00");
  assert.equal(hhmm(null), "");
});

test("the service's reply: counts and its own words pass; anything else is 'not working'", () => {
  const ok = readSuggestReply({
    status: "suggested", agent_log_id: "x", saved: 12, dropped: 1, open_jobs: 15, no_one_free: 3,
    message: "12 suggestions for 15 open jobs. 3 jobs have no certified person free in the next 10 work days.",
  });
  assert.equal(ok.saved, 12);
  assert.equal(ok.message.startsWith("12 suggestions"), true);
  assert.ok(isSuggestMessage("1 suggestion for 1 open job."));
  assert.ok(isSuggestMessage("0 suggestions for 2 open jobs. 1 job has no certified person free in the next 10 work days."));
  assert.equal(readSuggestReply({ status: "not_asked", message: SUGGEST_MESSAGES.office }).message, SUGGEST_MESSAGES.office);
  assert.equal(readSuggestReply({ status: "error", message: "Traceback: ..." }).message, SUGGEST_MESSAGES.broken);
  assert.equal(readSuggestReply({ status: "suggested", message: "1 suggestion for 1 open job." }).message,
               SUGGEST_MESSAGES.broken, "a press with no log id is not trusted");
  assert.equal(readSuggestReply(null).message, SUGGEST_MESSAGES.broken);
  assert.equal(readSuggestReply({ status: "suggested", agent_log_id: "x", message: "1 suggestion for 1 open job.", saved: -3 }).saved, 0);
});
