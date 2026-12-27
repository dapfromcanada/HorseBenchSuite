import { Blocks, House, ListChecks, Settings, type LucideIcon } from "lucide-react";

/**
 * The menu: the same items, order and words on every device (GUI_Standards.md §6).
 *
 * Built after sign-in (modules/foundation/SPEC.md, "Screens" and "Menu per person", Derek
 * 2026-12-10): Home, then Setup for an admin, then ONE ITEM PER MODULE WHOSE `in_menu` IS TRUE,
 * then Settings, last, for an admin or someone with `vendors` (slice 5.4: the caller passes `settings`),
 * straight from foundation_my_modules() (its `name` and its order: core first, then by name).
 * Never a fixed list of modules in the app, and no rule about roles here: the database decides
 * `in_menu` from permissions (Money follows 'billing', slice 5.1), the admin's choices for that
 * person, modules not built yet (Reports) and modules that are off. Foundation's own row is never
 * in the menu either.
 *
 * The menu is tidiness, not a lock: a module that's on but hidden from someone's menu still opens
 * from a link (its page and routes check "on for the business", not `in_menu`), and the database
 * still decides what data they see.
 *
 * Each module item opens `/m/<code>`, the module's own page, or its home in `homes`. Every module
 * item has the same icon: the database names no icon, and a list of icons by module code would be
 * a fixed list.
 */
export type MenuItem = { label: string; to: string; icon: LucideIcon };

/**
 * One row of foundation_my_modules(). `in_menu` can be missing only in a signed-in person saved
 * on this device before Menu per person, opened with no signal; the next time the server answers,
 * the app reads foundation_my_modules() again and saves it (lib/session.tsx).
 */
export type MyModule = { code: string; name: string; core: boolean; in_menu?: boolean };

export const HOME_ITEM: MenuItem = { label: "Home", to: "/", icon: House };
export const SETUP_ITEM: MenuItem = { label: "Setup", to: "/setup", icon: ListChecks };
/** Slice 5.4 (overseer, 2026-12-21): last, for an admin or someone with `vendors` (lib/settings.ts). */
export const SETTINGS_ITEM: MenuItem = { label: "Settings", to: "/settings", icon: Settings };

/** The module that is always on but has no menu item and no page of its own. */
export const BEHIND_THE_SCENES_MODULE = "foundation";

/**
 * The one role default the app keeps for such an old saved copy (foundation SPEC, "Menu per
 * person": Money is never offered to a tech). Audit C10, Derek 2026-12-17: the old copy says
 * nothing about which modules are built, so a module not built yet still shows there until the
 * next connection; only this rule is copied here, to keep the list in the app to one line.
 * Kept after slice 5.1 (overseer 2026-12-19): it only hides, so a tech switched on for 'billing'
 * goes without Money offline on such an old copy until the next connection.
 */
const NOT_OFFERED_TO: Readonly<Record<string, string>> = { money: "tech" };

/**
 * The modules that get a menu item: those foundation_my_modules() marks `in_menu`, in its order.
 * A row with no `in_menu` (an old saved copy) shows, except foundation and a module not offered
 * to this role.
 */
export function menuModules(modules: readonly MyModule[], role?: string): MyModule[] {
  return modules.filter(
    (m) => m.in_menu ?? (m.code !== BEHIND_THE_SCENES_MODULE && (role === undefined || NOT_OFFERED_TO[m.code] !== role)),
  );
}

/**
 * The modules that have a page at /m/<code>: every one that's on for the business, except
 * foundation, whether or not it's in this person's menu.
 */
export function pageModules(modules: readonly MyModule[]): MyModule[] {
  return modules.filter((m) => m.code !== BEHIND_THE_SCENES_MODULE);
}

export function modulePath(code: string): string {
  return `/m/${encodeURIComponent(code)}`;
}

/**
 * `homes` only says WHERE an item goes for a module whose list isn't at /m/<code> (customers'
 * list is /customers). It never adds or removes an item: a code in `homes` that isn't in
 * `modules` shows nothing.
 *
 * `under` (slice 5.5) adds items right after a module's own item, only while that module has an
 * item: Money -> Quotes, Parts -> To buy (slice 5.7). A code in `under` whose module isn't in the menu adds nothing,
 * except a code in `alone` (explore phase 5 #1, overseer 2026-12-27): its items still show, in the
 * module's place, while the module is on for the business but hidden from this person's menu. Money
 * follows 'billing', but Quotes follows `quotes`: office with Make invoices off keeps Quotes. A module
 * that is off adds nothing, `alone` or not.
 */
export function buildMenu(
  modules: readonly MyModule[],
  isAdmin: boolean,
  homes: Readonly<Record<string, string>> = {},
  role?: string,
  settings = false,
  under: Readonly<Record<string, readonly MenuItem[]>> = {},
  alone: readonly string[] = [],
): MenuItem[] {
  const shown = new Set(menuModules(modules, role).map((m) => m.code));
  return [
    HOME_ITEM,
    ...(isAdmin ? [SETUP_ITEM] : []),
    ...pageModules(modules).flatMap((m) =>
      shown.has(m.code)
        ? [{ label: m.name, to: homes[m.code] ?? modulePath(m.code), icon: Blocks }, ...(under[m.code] ?? [])]
        : alone.includes(m.code)
          ? [...(under[m.code] ?? [])]
          : [],
    ),
    ...(settings ? [SETTINGS_ITEM] : []),
  ];
}

/**
 * An item is "where you are" on its own page and on every page under it (/m/people/person/x is
 * still People; /setup/business-details is still Setup). Home ("/") only on itself.
 */
export function isUnder(pathname: string, to: string): boolean {
  return to === "/" ? pathname === "/" : pathname === to || pathname.startsWith(`${to}/`);
}

/**
 * The one item that is "where you are": the closest one (slice 5.5). /m/money/quotes/x is Quotes,
 * not Money, though it's under both; /m/money/invoice/x is still Money. None: undefined.
 */
export function hereItem(items: readonly MenuItem[], pathname: string): string | undefined {
  let best: string | undefined;
  for (const { to } of items) if (isUnder(pathname, to) && (best === undefined || to.length > best.length)) best = to;
  return best;
}

/** §6: at most 5 items on the bottom bar; the rest go under "More". */
export const BOTTOM_BAR_MAX = 5;
