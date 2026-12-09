import type { ComponentType } from "react";

/**
 * Slice (l): inventory's and money's screens, mounted before their `ui/index.tsx` exist.
 *
 * The overseer asked (2026-12-09) for /m/inventory/* and /m/money/* to be wired on shell/phase3
 * now, so each module can merge it and see its own screens run. Shell can't write a stub inside
 * modules/<name>/ui (the guard), and a static import of a file that isn't there yet breaks the
 * build. So the app looks for each file at build time (Vite's import.meta.glob; an empty match is
 * not an error) and mounts the named export when the file has it. Until then the route isn't
 * mounted and /m/<code> stays the "isn't built yet" page, as before.
 *
 * Agreed names (mail, 2026-12-09): `InventoryRoutes` (inventory), `MoneyRoutes` (money), each a
 * <Routes> relative to /m/<code>. Once both modules have committed them, these become ordinary
 * imports in App.tsx, like jobs' and scheduling's, and this file goes.
 */
const found = import.meta.glob<Record<string, unknown>>(["@modules/inventory/ui/index.tsx", "@modules/money/ui/index.tsx"], {
  eager: true,
});

function routesOf(module: string, exportName: string): ComponentType | null {
  const entry = Object.entries(found).find(([path]) => path.includes(`/${module}/ui/index.tsx`));
  const component = entry?.[1][exportName];
  return typeof component === "function" ? (component as ComponentType) : null;
}

export const InventoryRoutes = routesOf("inventory", "InventoryRoutes");
export const MoneyRoutes = routesOf("money", "MoneyRoutes");
