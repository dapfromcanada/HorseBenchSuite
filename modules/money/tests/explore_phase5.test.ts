// Exploratory pass 2026-12-27 (overseer, explore-phase5 #9, #11, #23): words on the quote, change order
// and Quoted vs actual screens.
import { test } from "node:test";
import assert from "node:assert/strict";
import { approveMessage, approveTitle, jobLinkWords, qvaRowNote, quoteListTotalWords, quoteTotalWords } from "../ui/rules.ts";

const quote = (style: string, total: number, estimate: number | null = null) => ({ style, total_cents: total, estimate_cents: estimate, currency: "CAD" });

test("#9: a time and materials quote with nothing priced never says its total is $0.00", () => {
  assert.equal(quoteTotalWords(quote("time_and_materials", 0, 240000)), "Time and materials");
  assert.equal(quoteTotalWords(quote("time_and_materials", 0)), "Time and materials");
});

test("#9: in the Quotes list it gives the estimate, when there is one", () => {
  assert.equal(quoteListTotalWords(quote("time_and_materials", 0, 240000)), "T&M, about $2,400.00");
  assert.equal(quoteListTotalWords(quote("time_and_materials", 0)), "T&M");
  assert.equal(quoteListTotalWords(quote("time_and_materials", 0, 0)), "T&M");
});

test("#9: any quote with a total shows it, and so does a set price of $0.00", () => {
  for (const words of [quoteTotalWords, quoteListTotalWords]) {
    assert.equal(words(quote("time_and_materials", 50000, 240000)), "$500.00");
    assert.equal(words(quote("full", 903000)), "$9,030.00");
    assert.equal(words(quote("full", 0)), "$0.00");
  }
});

test("#9: the approve question doesn't say $0.00 either", () => {
  assert.equal(approveTitle("Q-1002", quote("time_and_materials", 0, 240000)), "Approve Q-1002 to send, time and materials?");
  assert.equal(approveTitle("Q-1001", quote("full", 480000)), "Approve Q-1001 to send, $4,800.00?");
});

test("#11: approving a change order never says to copy it; a quote still does", () => {
  assert.equal(approveMessage(true), "It can't be changed after. Add another change order for more work.");
  assert.equal(approveMessage(false), "It can't be changed after. Copy it to make a new version.");
});

test("#11: the change order's job link names the job", () => {
  assert.equal(jobLinkWords(1361), "Job 1361");
  assert.equal(jobLinkWords(null), "Open the job");
});

test("#23: Material's cost, and what Outside's actual is, go under the row's name", () => {
  assert.equal(qvaRowNote({ kind: "material", actual_cents: 0, actual_cost_cents: 0 }), "Cost $0.00");
  assert.equal(qvaRowNote({ kind: "material", actual_cents: null, actual_cost_cents: 20000 }), "Cost $200.00");
  assert.equal(qvaRowNote({ kind: "outside", actual_cents: 680000, actual_cost_cents: 680000 }), "Actual is cost, before markup");
});

test("#23: no note for a cost the person can't see, or for the other rows", () => {
  assert.equal(qvaRowNote({ kind: "material", actual_cents: 30000, actual_cost_cents: null }), null);
  assert.equal(qvaRowNote({ kind: "outside", actual_cents: null, actual_cost_cents: null }), null);
  assert.equal(qvaRowNote({ kind: "permit", actual_cents: 25000, actual_cost_cents: 25000 }), null);
  assert.equal(qvaRowNote({ kind: "labour", actual_cents: 30000, actual_cost_cents: null }), null);
});
