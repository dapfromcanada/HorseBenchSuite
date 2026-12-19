import { test } from "node:test";
import assert from "node:assert/strict";
import {
  ROLES,
  changesToSave,
  choiceOptions,
  defaultLabel,
  formFromRows,
  key,
  type PermissionRow,
  type ShopDefaultRow,
} from "../ui/rolePermissionsRules.ts";

const PERMS: PermissionRow[] = [
  { code: "stock", label: "Receive stock, count stock, put parts on any job", sort_order: 40, office_default: true, tech_default: false },
  { code: "customers", label: "Add and change customers, sites, equipment; import", sort_order: 10, office_default: true, tech_default: false },
];

test("the two roles with shop defaults are office and tech, in that order", () => {
  assert.deepEqual(ROLES.map((r) => r.role), ["office", "tech"]);
  assert.deepEqual(ROLES.map((r) => r.label), ["Office", "Tech"]);
});

test("with no shop defaults every choice is 'use the default' (empty)", () => {
  const form = formFromRows(PERMS, []);
  assert.equal(form[key("office", "stock")], "");
  assert.equal(form[key("tech", "customers")], "");
  assert.equal(Object.keys(form).length, 4);
});

test("stored shop defaults show as On or Off", () => {
  const shop: ShopDefaultRow[] = [
    { role: "tech", permission: "stock", is_on: true },
    { role: "office", permission: "customers", is_on: false },
  ];
  const form = formFromRows(PERMS, shop);
  assert.equal(form[key("tech", "stock")], "on");
  assert.equal(form[key("office", "customers")], "off");
  assert.equal(form[key("office", "stock")], "");
});

test("a shop default for a permission not on the list is ignored", () => {
  const form = formFromRows(PERMS, [{ role: "tech", permission: "gone", is_on: true }]);
  assert.equal(form[key("tech", "gone")], undefined);
});

test("the default choice says what the built-in default is", () => {
  assert.equal(defaultLabel(true), "Default (on)");
  assert.equal(defaultLabel(false), "Default (off)");
  assert.deepEqual(choiceOptions(), [
    { value: "on", label: "On" },
    { value: "off", label: "Off" },
  ]);
});

test("only changed choices are saved, as on, off or null (back to the default), in list order", () => {
  const saved = formFromRows(PERMS, [{ role: "tech", permission: "stock", is_on: true }]);
  const form = { ...saved, [key("tech", "stock")]: "", [key("office", "customers")]: "off" } as typeof saved;
  assert.deepEqual(changesToSave(PERMS, saved, form), [
    { role: "office", permission: "customers", isOn: false },
    { role: "tech", permission: "stock", isOn: null },
  ]);
  assert.deepEqual(changesToSave(PERMS, saved, saved), []);
});
