/**
 * Settings, Permissions shows an add-on's permission (`manuals`, `stations`, `manufacturing`) only
 * while the business has that add-on on, as the Person page does (Phase 6 slices 6.1 to 6.3).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { shownPermissions, type PermissionRow } from "../ui/rolePermissionsRules.ts";

const row = (code: string, sort_order: number, add_on: string | null): PermissionRow => ({
  code,
  label: code,
  sort_order,
  office_default: true,
  tech_default: false,
  add_on,
});
const LIST = [row("manufacturing", 130, "manufacturing"), row("manuals", 110, "manuals"), row("stock", 40, null)];
const codes = (on: string[]) => shownPermissions(LIST, on).map((p) => p.code);

test("with the add-ons off, only the permissions that belong to no add-on show", () => {
  assert.deepEqual(codes([]), ["stock"]);
  assert.deepEqual(codes(["jobs", "inventory"]), ["stock"]);
});

test("an add-on that is on shows its own permission and no other add-on's, in list order", () => {
  assert.deepEqual(codes(["manuals"]), ["stock", "manuals"]);
  assert.deepEqual(codes(["manufacturing", "manuals"]), ["stock", "manuals", "manufacturing"]);
});
