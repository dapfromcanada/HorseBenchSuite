import { Ellipsis } from "lucide-react";
import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { NavLink, useLocation } from "react-router";
import { useLayout, useLeftHanded, type Layout } from "@/lib/device";
import { cn } from "@/lib/cn";
import { BOTTOM_BAR_MAX, type MenuItem } from "./menu";

/**
 * The frame around every screen (GUI_Standards.md §4, §6).
 * - Top bar (signed in only): the business name, the person's name and role. Nothing else.
 * - Desktop (mouse): side menu on the left; a page's buttons sit in the page.
 * - Touch: bottom bar (at most 5 items, the rest under "More", same order and words as the
 *   side menu); a page's buttons sit just above it, on the right in thumb reach, or on the left
 *   for a left-handed person.
 * Desktop or touch is decided by touch, not screen size (src/lib/device.ts).
 * The menu items are given by the caller: the app builds them from foundation_my_modules()
 * (src/components/app/menu.ts). There is no fixed list here.
 *
 * The frame is one full-height column: top bar, the page (scrolls), and on touch the bottom
 * stack. Nothing floats over the page, so nothing can hide a field.
 */
export type FrameUser = { businessName: string; fullName: string; roleName: string };

type FrameInfo = { layout: Layout; actionsTarget: HTMLElement | null; leftHanded: boolean };
const FrameContext = createContext<FrameInfo>({ layout: "desktop", actionsTarget: null, leftHanded: false });

/** Used by page layouts (FormPage) to place their buttons. */
export function useFrame(): FrameInfo {
  return useContext(FrameContext);
}

export function TopBar({ user }: { user: FrameUser }) {
  return (
    <header className="flex min-h-touch shrink-0 print:hidden flex-wrap items-center justify-between gap-x-4 border-b border-border bg-surface px-4 py-2">
      <span data-testid="business-name" className="text-emphasis font-semibold text-text">
        {user.businessName}
      </span>
      <span data-testid="user-name-role" className="text-body text-text-muted">
        {user.fullName} · {user.roleName}
      </span>
    </header>
  );
}

/**
 * An item is "where you are" on its own page and on every page under it (/m/people/person/x is
 * still People; /setup/business-details is still Setup). Home ("/") only on itself.
 */
export function isUnder(pathname: string, to: string): boolean {
  return to === "/" ? pathname === "/" : pathname === to || pathname.startsWith(`${to}/`);
}

function itemClass(active: boolean): string {
  return cn(
    "flex min-h-touch items-center gap-3 rounded-control px-3 text-body",
    active ? "bg-primary text-on-primary" : "text-text",
  );
}

export function SideMenu({ items }: { items: MenuItem[] }) {
  return (
    <nav aria-label="Menu" className="w-menu shrink-0 print:hidden border-r border-border bg-surface p-3">
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {items.map(({ label, to, icon: Icon }) => (
          <li key={to}>
            <NavLink to={to} end={to === "/"} className={({ isActive }) => itemClass(isActive)}>
              <Icon aria-hidden="true" className="size-4" />
              {label}
            </NavLink>
          </li>
        ))}
      </ul>
    </nav>
  );
}

function barItemClass(active: boolean): string {
  return cn(
    "flex min-h-touch flex-col items-center justify-center gap-1 rounded-control text-note",
    active ? "bg-primary text-on-primary" : "text-text",
  );
}

/**
 * Touch menu: at most 5 places. With more items, the first 4 show and "More" opens the rest in
 * a list just above the bar, in the same order and words as the side menu (§6).
 */
export function BottomBar({ items }: { items: MenuItem[] }) {
  const more = items.length > BOTTOM_BAR_MAX;
  const shown = more ? items.slice(0, BOTTOM_BAR_MAX - 1) : items;
  const rest = more ? items.slice(BOTTOM_BAR_MAX - 1) : [];
  const [open, setOpen] = useState(false);
  const { pathname } = useLocation();
  const inRest = rest.some((r) => isUnder(pathname, r.to));
  // Going somewhere closes the "More" list.
  useEffect(() => setOpen(false), [pathname]);
  return (
    <nav aria-label="Menu" className="print:hidden border-t border-border bg-surface px-2 py-1">
      {open ? (
        <ul id="menu-more" data-testid="menu-more" className="m-0 flex list-none flex-col gap-1 border-b border-border p-0 pb-1">
          {rest.map(({ label, to, icon: Icon }) => (
            <li key={to}>
              <NavLink to={to} end={to === "/"} className={({ isActive }) => itemClass(isActive)}>
                <Icon aria-hidden="true" className="size-4" />
                {label}
              </NavLink>
            </li>
          ))}
        </ul>
      ) : null}
      <ul className="m-0 flex list-none justify-around gap-1 p-0">
        {shown.map(({ label, to, icon: Icon }) => (
          <li key={to} className="flex-1">
            <NavLink to={to} end={to === "/"} className={({ isActive }) => barItemClass(isActive)}>
              <Icon aria-hidden="true" className="size-4" />
              {label}
            </NavLink>
          </li>
        ))}
        {more ? (
          <li className="flex-1">
            <button
              type="button"
              aria-expanded={open}
              aria-controls="menu-more"
              onClick={() => setOpen((o) => !o)}
              className={cn("w-full border-0 bg-transparent", barItemClass(inRest && !open))}
            >
              <Ellipsis aria-hidden="true" className="size-4" />
              More
            </button>
          </li>
        ) : null}
      </ul>
    </nav>
  );
}
function Frame({
  top,
  menu,
  children,
  layout,
  hand,
}: {
  top: ReactNode;
  menu: MenuItem[] | null;
  children: ReactNode;
  layout?: Layout;
  hand?: Hand;
}) {
  const detected = useLayout();
  const savedLeft = useLeftHanded();
  const leftHanded = hand ? hand === "left" : savedLeft;
  const mode = layout ?? detected;
  const [actionsTarget, setActionsTarget] = useState<HTMLElement | null>(null);
  return (
    <FrameContext.Provider value={{ layout: mode, actionsTarget, leftHanded }}>
      <div
        data-layout={mode}
        data-hand={leftHanded ? "left" : "right"}
        className="flex h-dvh flex-col bg-background text-text"
      >
        {top}
        {mode === "desktop" ? (
          <div className="flex min-h-0 flex-1">
            {menu ? <SideMenu items={menu} /> : null}
            {/* The padding sits inside the scroller, so a list's sticky headings stop at its very
                top edge and no row shows above them (jobs' note 2026-12-12). */}
            <main className="min-w-0 flex-1 overflow-auto">
              <div className="p-8">{children}</div>
            </main>
          </div>
        ) : (
          <>
            <main className="min-h-0 flex-1 overflow-auto px-4 py-6">{children}</main>
            <div className="shrink-0">
              <div
                ref={setActionsTarget}
                data-testid="touch-actions"
                className={cn(
                  "flex flex-wrap gap-3 px-4 empty:hidden",
                  menu ? "py-3" : "pt-3 pb-6",
                  leftHanded ? "flex-row-reverse justify-end" : "justify-end",
                )}
              />
              {menu ? <BottomBar items={menu} /> : null}
            </div>
          </>
        )}
      </div>
    </FrameContext.Provider>
  );
}

/** Which hand the touch layout is mirrored for. */
export type Hand = "right" | "left";

/**
 * Signed-in frame. `layout` and `hand` are only passed by stories and tests; the app detects the
 * layout and reads the hand from the person's saved setting (hbs.hand).
 */
export function AppFrame({
  user,
  menu,
  children,
  layout,
  hand,
}: {
  user: FrameUser;
  menu: MenuItem[];
  children: ReactNode;
  layout?: Layout;
  hand?: Hand;
}) {
  return (
    <Frame top={<TopBar user={user} />} menu={menu} layout={layout} hand={hand}>
      {children}
    </Frame>
  );
}

/** Frame for Sign in, Forgot password and Set password: nobody is signed in, so there is no
 *  business or person for a top bar, and no menu. */
export function SignedOutFrame({ children, layout }: { children: ReactNode; layout?: Layout }) {
  return (
    <Frame top={null} menu={null} layout={layout}>
      {children}
    </Frame>
  );
}
