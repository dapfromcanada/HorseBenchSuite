import { Ellipsis } from "lucide-react";
import { createContext, useContext, useState, type ReactNode } from "react";
import { NavLink } from "react-router";
import { useLayout, useLeftHanded, type Layout } from "@/lib/device";
import { cn } from "@/lib/cn";
import { BOTTOM_BAR_MAX, MENU, type MenuItem } from "./menu";

/**
 * The frame around every screen (GUI_Standards.md §4, §6).
 * - Top bar (signed in only): the business name, the person's name and role. Nothing else.
 * - Desktop (mouse): side menu on the left; a page's buttons sit in the page.
 * - Touch: bottom bar (at most 5 items, the rest under "More", same order and words as the
 *   side menu); a page's buttons sit just above it, on the right in thumb reach, or on the left
 *   for a left-handed person.
 * Desktop or touch is decided by touch, not screen size (src/lib/device.ts).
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
    <header className="flex min-h-touch shrink-0 flex-wrap items-center justify-between gap-x-4 border-b border-border bg-surface px-4 py-2">
      <span data-testid="business-name" className="text-emphasis font-semibold text-text">
        {user.businessName}
      </span>
      <span data-testid="user-name-role" className="text-body text-text-muted">
        {user.fullName} · {user.roleName}
      </span>
    </header>
  );
}

function itemClass(active: boolean): string {
  return cn(
    "flex min-h-touch items-center gap-3 rounded-control px-3 text-body",
    active ? "bg-primary text-on-primary" : "text-text",
  );
}

export function SideMenu({ items = MENU }: { items?: MenuItem[] }) {
  return (
    <nav aria-label="Menu" className="w-menu shrink-0 border-r border-border bg-surface p-3">
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {items.map(({ label, to, icon: Icon }) => (
          <li key={to}>
            <NavLink to={to} end className={({ isActive }) => itemClass(isActive)}>
              <Icon aria-hidden="true" className="size-4" />
              {label}
            </NavLink>
          </li>
        ))}
      </ul>
    </nav>
  );
}

export function BottomBar({ items = MENU }: { items?: MenuItem[] }) {
  const more = items.length > BOTTOM_BAR_MAX;
  const shown = more ? items.slice(0, BOTTOM_BAR_MAX - 1) : items;
  return (
    <nav aria-label="Menu" className="border-t border-border bg-surface px-2 py-1">
      <ul className="m-0 flex list-none justify-around gap-1 p-0">
        {shown.map(({ label, to, icon: Icon }) => (
          <li key={to} className="flex-1">
            <NavLink
              to={to}
              end
              className={({ isActive }) =>
                cn(
                  "flex min-h-touch flex-col items-center justify-center gap-1 rounded-control text-note",
                  isActive ? "bg-primary text-on-primary" : "text-text",
                )
              }
            >
              <Icon aria-hidden="true" className="size-4" />
              {label}
            </NavLink>
          </li>
        ))}
        {more ? (
          <li className="flex-1">
            {/* The "More" list arrives with the sixth menu item (slice d). */}
            <span className="flex min-h-touch flex-col items-center justify-center gap-1 text-note text-text">
              <Ellipsis aria-hidden="true" className="size-4" />
              More
            </span>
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
}: {
  top: ReactNode;
  menu: boolean;
  children: ReactNode;
  layout?: Layout;
}) {
  const detected = useLayout();
  const leftHanded = useLeftHanded();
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
            {menu ? <SideMenu /> : null}
            <main className="min-w-0 flex-1 overflow-auto p-8">{children}</main>
          </div>
        ) : (
          <>
            <main className="min-h-0 flex-1 overflow-auto px-4 py-6">{children}</main>
            <div className="shrink-0">
              <div
                ref={setActionsTarget}
                data-testid="touch-actions"
                className={cn(
                  "flex gap-3 px-4 empty:hidden",
                  menu ? "py-3" : "pt-3 pb-6",
                  leftHanded ? "flex-row-reverse justify-end" : "justify-end",
                )}
              />
              {menu ? <BottomBar /> : null}
            </div>
          </>
        )}
      </div>
    </FrameContext.Provider>
  );
}

/** Signed-in frame. `layout` is only passed by stories and tests; the app detects it. */
export function AppFrame({ user, children, layout }: { user: FrameUser; children: ReactNode; layout?: Layout }) {
  return (
    <Frame top={<TopBar user={user} />} menu layout={layout}>
      {children}
    </Frame>
  );
}

/** Frame for Sign in, Forgot password and Set password: nobody is signed in, so there is no
 *  business or person for a top bar, and no menu. */
export function SignedOutFrame({ children, layout }: { children: ReactNode; layout?: Layout }) {
  return (
    <Frame top={null} menu={false} layout={layout}>
      {children}
    </Frame>
  );
}
