// Asking before leaving Business details with unsaved changes by a link in the app (audit X8).
// Run: node --test modules/foundation/tests/leave_guard.test.ts   (Node 24 runs .ts as is)
//
// Closing or reloading the tab already asks (beforeunload). A click on a menu link moved inside
// the app with no question, so the changes were lost. shouldAskOnClick says which clicks must ask.

import assert from "node:assert/strict";
import { test } from "node:test";
import { LEAVE_QUESTION, shouldAskOnClick, type LinkClick } from "../ui/leaveGuardRules.ts";

const base: LinkClick = {
  dirty: true,
  button: 0,
  metaKey: false,
  ctrlKey: false,
  shiftKey: false,
  altKey: false,
  defaultPrevented: false,
  href: "http://127.0.0.1:3000/people",
  target: "",
  download: false,
  origin: "http://127.0.0.1:3000",
  currentHref: "http://127.0.0.1:3000/setup/business-details",
};

test("a plain click on a menu link to another page asks when there are unsaved changes", () => {
  assert.equal(shouldAskOnClick(base), true);
});

test("no unsaved changes: never asks", () => {
  assert.equal(shouldAskOnClick({ ...base, dirty: false }), false);
});

test("a link to the same page (or only a #part of it) doesn't ask", () => {
  assert.equal(shouldAskOnClick({ ...base, href: base.currentHref }), false);
  assert.equal(shouldAskOnClick({ ...base, href: base.currentHref + "#tax" }), false);
});

test("a link that opens elsewhere and keeps this page doesn't ask (new tab, download, modifier keys, middle button)", () => {
  assert.equal(shouldAskOnClick({ ...base, target: "_blank" }), false);
  assert.equal(shouldAskOnClick({ ...base, download: true }), false);
  assert.equal(shouldAskOnClick({ ...base, ctrlKey: true }), false);
  assert.equal(shouldAskOnClick({ ...base, metaKey: true }), false);
  assert.equal(shouldAskOnClick({ ...base, shiftKey: true }), false);
  assert.equal(shouldAskOnClick({ ...base, altKey: true }), false);
  assert.equal(shouldAskOnClick({ ...base, button: 1 }), false);
});

test("a link to another site is left to the browser's own question (beforeunload)", () => {
  assert.equal(shouldAskOnClick({ ...base, href: "https://example.com/" }), false);
});

test("a click something else already handled doesn't ask twice", () => {
  assert.equal(shouldAskOnClick({ ...base, defaultPrevented: true }), false);
});

test("the question is plain words", () => {
  assert.equal(LEAVE_QUESTION, "You have changes that aren't saved. Leave this page without saving them?");
});
