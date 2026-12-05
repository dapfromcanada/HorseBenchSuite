import { Blocks, House, ListChecks, type LucideIcon } from "lucide-react";

/**
 * The menu: the same items, order and words on every device (GUI_Standards.md §6).
 *
 * Built after sign-in (modules/foundation/SPEC.md, "Screens"): Home, then Setup for an admin,
 * then ONE ITEM PER MODULE THAT IS ON, straight from foundation_my_modules() (its `name` and its
 * order: core first, then by name). Never a fixed list of modules in the app: a module that is
 * off has no item, and a new module appears without an app change.
 *
 * One named exception (SPEC.md, Menu row, 2026-12-05): foundation is always on but gets no menu
 * item. It is the behind-the-scenes part; its Business details screen is reached from the Setup
 * list. This is a rule about one module, not a list of what to show.
 *
 * Each module item opens `/m/<code>`, the module's own page. Until a module has screens that
 * page says it isn't built yet. Every module item has the same icon: the database names no icon,
 * and a list of icons by module code would be a fixed list.
 */
export type MenuItem = { label: string; to: string; icon: LucideIcon };

/** One row of foundation_my_modules(). */
export type MyModule = { code: string; name: string; core: boolean };

export const HOME_ITEM: MenuItem = { label: "Home", to: "/", icon: House };
export const SETUP_ITEM: MenuItem = { label: "Setup", to: "/setup", icon: ListChecks };

/** The module that is always on but has no menu item and no page of its own. */
export const BEHIND_THE_SCENES_MODULE = "foundation";

/** The modules that get a menu item: every one that's on, in its order, except foundation. */
export function menuModules(modules: readonly MyModule[]): MyModule[] {
  return modules.filter((m) => m.code !== BEHIND_THE_SCENES_MODULE);
}

export function modulePath(code: string): string {
  return `/m/${encodeURIComponent(code)}`;
}

/**
 * `homes` only says WHERE an item goes for a module whose list isn't at /m/<code> (customers'
 * list is /customers). It never adds or removes an item: a code in `homes` that isn't in
 * `modules` shows nothing.
 */
export function buildMenu(
  modules: readonly MyModule[],
  isAdmin: boolean,
  homes: Readonly<Record<string, string>> = {},
): MenuItem[] {
  return [
    HOME_ITEM,
    ...(isAdmin ? [SETUP_ITEM] : []),
    ...menuModules(modules).map((m) => ({ label: m.name, to: homes[m.code] ?? modulePath(m.code), icon: Blocks })),
  ];
}

/** §6: at most 5 items on the bottom bar; the rest go under "More". */
export const BOTTOM_BAR_MAX = 5;
