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
 * A second named exception (Derek, DECISIONS 2026-12-10, finding 62): Money has no item for a tech.
 * The database shows a tech no invoices, so the item only opened an empty page. A tech who opens
 * a money address anyway gets money's own "Only the office can see invoices.". Also a rule about
 * one module and one role, not a list of what to show; the database has no "roles" per module.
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

/** Money: only the office (Admin and office) has its menu item; a tech's has none. */
export const OFFICE_ONLY_MODULE = "money";
export const TECH_ROLE = "tech";

/**
 * The modules that get a menu item: every one that's on, in its order, except foundation, and
 * except money for a tech. `role` is the person's role code (owner, office, tech).
 */
export function menuModules(modules: readonly MyModule[], role: string | null = null): MyModule[] {
  return modules.filter(
    (m) => m.code !== BEHIND_THE_SCENES_MODULE && !(m.code === OFFICE_ONLY_MODULE && role === TECH_ROLE),
  );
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
  role: string | null = null,
): MenuItem[] {
  return [
    HOME_ITEM,
    ...(isAdmin ? [SETUP_ITEM] : []),
    ...menuModules(modules, role).map((m) => ({ label: m.name, to: homes[m.code] ?? modulePath(m.code), icon: Blocks })),
  ];
}

/** §6: at most 5 items on the bottom bar; the rest go under "More". */
export const BOTTOM_BAR_MAX = 5;
