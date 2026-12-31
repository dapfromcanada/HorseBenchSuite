/**
 * Settings, Permissions (Phase 5 slice 5.1): the shop's default for each role. Pure rules, so the
 * node tests can run them without React.
 *
 * Each permission has a choice per role: "" (use the built-in default), "on" or "off". Saving
 * sends only the choices that changed: on, off, or null (back to the built-in default).
 */

export type Role = "office" | "tech";
export type Choice = "" | "on" | "off";

export type PermissionRow = {
  code: string;
  label: string;
  sort_order: number;
  office_default: boolean;
  tech_default: boolean;
  /** The add-on this permission belongs to; none or null: always shown. */
  add_on?: string | null;
};

export type ShopDefaultRow = { role: string; permission: string; is_on: boolean };

export type Form = Record<string, Choice>;

export type Change = { role: Role; permission: string; isOn: boolean | null };

export const ROLES: ReadonlyArray<{ role: Role; label: string }> = [
  { role: "office", label: "Office" },
  { role: "tech", label: "Tech" },
];

export const SCREEN = "Permissions";
export const ADMIN_ONLY = "Only an admin can change permissions. Ask your admin.";
export const INTRO =
  "What office people and techs may do, unless a person's own switch says otherwise. An admin can always do everything.";
export const SAVED = "Saved.";

/** The database's own refusals, shown as they are. */
export const DATABASE_MESSAGES: ReadonlyArray<string> = [
  "Only an admin can change this.",
  "There is no such permission.",
  "There is no such role.",
  "An admin always has every permission.",
];

export const key = (role: Role, permission: string) => `${role}:${permission}`;

export const defaultLabel = (builtIn: boolean) => `Default (${builtIn ? "on" : "off"})`;

/** The choices besides the default (the default is the select's first, empty choice). */
export const choiceOptions = () => [
  { value: "on", label: "On" },
  { value: "off", label: "Off" },
];

export const builtIn = (p: PermissionRow, role: Role) => (role === "office" ? p.office_default : p.tech_default);

export function sortPermissions(perms: ReadonlyArray<PermissionRow>): PermissionRow[] {
  return [...perms].sort((a, b) => a.sort_order - b.sort_order);
}

/** The list to show, in order: an add-on's permission only while the business has that add-on on. */
export function shownPermissions(
  perms: ReadonlyArray<PermissionRow>,
  modulesOn: ReadonlyArray<string>,
): PermissionRow[] {
  return sortPermissions(perms.filter((p) => !p.add_on || modulesOn.includes(p.add_on)));
}

export function formFromRows(perms: ReadonlyArray<PermissionRow>, shop: ReadonlyArray<ShopDefaultRow>): Form {
  const form: Form = {};
  for (const p of perms) for (const { role } of ROLES) form[key(role, p.code)] = "";
  for (const s of shop) {
    const k = `${s.role}:${s.permission}`;
    if (k in form) form[k] = s.is_on ? "on" : "off";
  }
  return form;
}

export function changesToSave(perms: ReadonlyArray<PermissionRow>, saved: Form, form: Form): Change[] {
  const out: Change[] = [];
  for (const p of sortPermissions(perms)) {
    for (const { role } of ROLES) {
      const k = key(role, p.code);
      if ((form[k] ?? "") === (saved[k] ?? "")) continue;
      const c = form[k] ?? "";
      out.push({ role, permission: p.code, isOn: c === "" ? null : c === "on" });
    }
  }
  return out;
}

export const sameForm = (a: Form, b: Form) =>
  Object.keys({ ...a, ...b }).every((k) => (a[k] ?? "") === (b[k] ?? ""));
