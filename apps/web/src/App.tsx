import { AiRoutes } from "@modules/ai/ui";
import { CUSTOMERS_ROUTE, customersRoutes, VENDORS_ROUTE } from "@modules/customers/ui";
import { BUSINESS_DETAILS_ROUTE, BusinessDetails, ROLE_PERMISSIONS_ROUTE, RolePermissions } from "@modules/foundation/ui";
import { InventoryRoutes, paths as inventoryPaths } from "@modules/inventory/ui";
import { JobsRoutes, paths as jobsPaths } from "@modules/jobs/ui";
import { ManualsRoutes } from "@modules/manuals/ui";
import { ManufacturingRoutes } from "@modules/manufacturing/ui";
import { MONEY_QUOTES_ROUTE, MONEY_SETTINGS_ROUTE, MoneyRoutes } from "@modules/money/ui";
import { PeopleRoutes } from "@modules/people/ui";
import { SchedulingRoutes } from "@modules/scheduling/ui";
import { KIOSK_ROUTE, KioskPage, StationsRoutes } from "@modules/stations/ui";
import { FileText, ShoppingCart } from "lucide-react";
import { useMemo, useSyncExternalStore, type ReactNode } from "react";
import { Navigate, Route, Routes, useLocation, useNavigate } from "react-router";
import { AppFrame, SignedOutFrame } from "@/components/app/AppFrame";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { buildMenu, type MenuItem, type MyModule } from "@/components/app/menu";
import { useBuyOffer } from "@/lib/buy";
import { getSnapshot, subscribe } from "@/lib/offline/store";
import { setupUnfinished, useSession } from "@/lib/session";
import { useQuotesOffer } from "@/lib/quotes";
import { useSettingsOffer } from "@/lib/settings";
import { ForgotPassword } from "@/pages/ForgotPassword";
import { Home } from "@/pages/Home";
import { ModulePage } from "@/pages/ModulePage";
import { NotFound } from "@/components/app/NotFound";
import { SetPassword } from "@/pages/SetPassword";
import { Settings, SETTINGS_ROUTE } from "@/pages/Settings";
import { SetupList } from "@/pages/SetupList";
import { SignIn } from "@/pages/SignIn";
import { WORK_ORDERS_SETTING_ROUTE, WorkOrdersSetting } from "@/pages/WorkOrdersSetting";

/**
 * Routing. Signed out: Sign in, Forgot password, Set password (an expired link lands here
 * signed out). Signed in: Home, Setup (admin), Business details (foundation's screen, the
 * route its setup step names), Settings, Permissions (foundation's screen, admin only; Phase 5
 * slice 5.1), Work orders (the shop setting, admin only; slice 5.2), Settings (slice 5.4: Vendors with
 * `vendors`, Permissions and Work orders for an admin), a page per module that is on, and Set password (a working
 * invite or reset link signs the person in first). There is no "Create account" route anywhere (only approved accounts).
 *
 * Module screens come from each module's `ui/` (@modules/<name>/ui), signed in only, and only
 * while that module is on for the business (otherwise back to Home). Each screen limits itself by
 * role; the database is the real lock.
 *   people     everything under /m/people (its own <Routes>)
 *   customers  its 11 routes (/customers, /sites/..., /equipment/...)
 *   jobs       everything under /m/jobs (Jobs, Job, Add/Edit job, Mark done, Job types)
 *   scheduling everything under /m/scheduling (Schedule / My schedule by role, Schedule a job)
 *   inventory  everything under /m/inventory (Parts, Part, Add/Edit part, Stock locations, To buy)
 *   manufacturing everything under /m/manufacturing (Products, Product, bills and steps, Orders,
 *              Order; slice 6.3)
 *   manuals    everything under /m/manuals (Manuals with search and Ask, Add manual, Manual; slice
 *              6.1); Add talks to the converter at VITE_HBS_MANUALS_URL (default
 *              http://127.0.0.1:8788), Ask to the AI service's POST /manuals/ask
 *   stations   everything under /m/stations (Stations, Station, badges, the live board; slice 6.2)
 *   money     everything under /m/money (Invoices, Invoice, lines, Record payment, Print, Money settings)
 *   ai         everything under /m/ai (Ask, and the admin's Usage); Ask talks to the AI service at
 *              VITE_HBS_AI_URL (default http://127.0.0.1:8787)
 *
 * The kiosk (/kiosk, stations, slice 6.2) is the one screen outside all of this: no app frame, no
 * menu and no sign-in, signed in or not. It uses only the device key it is given, and the database
 * (stations_scan) is the lock.
 */

/**
 * Where a module's menu item goes when the module's list isn't at /m/<code>. Routes only: which
 * items the menu shows still comes from foundation_my_modules() alone.
 */
const MODULE_HOMES: Readonly<Record<string, string>> = { customers: CUSTOMERS_ROUTE };

/**
 * With no signal (or the app opened offline), Jobs opens My jobs: the office list needs the
 * server, and My jobs works from the tablet (exploratory pass 2026-12-12, E5).
 */
const OFFLINE_HOMES: Readonly<Record<string, string>> = { ...MODULE_HOMES, jobs: jobsPaths.tablet };

/**
 * Signed out, any address goes to Sign in and remembers where it was going in the address itself
 * (/sign-in?from=/m/inventory); after sign-in the app opens it (E15). In the address, not in the
 * browser's history: the browser keeps history across a second visit to the same address, so a plain
 * /sign-in could still carry an old one. Only an address inside the app ("/..." but not "//..." or
 * with a backslash); anything else, Sign in itself, or none: Home.
 */
function signInFrom(pathname: string, search: string): string {
  return pathname === "/" ? "/sign-in" : `/sign-in?from=${encodeURIComponent(`${pathname}${search}`)}`;
}
function afterSignIn(search: string): string {
  const from = new URLSearchParams(search).get("from");
  if (from === null || !from.startsWith("/") || from.startsWith("//") || from.includes("\\") || from.startsWith("/sign-in")) return "/";
  return from;
}

/** Money -> Quotes (slice 5.5), right under Money in the menu. */
const QUOTES_ITEM: MenuItem = { label: "Quotes", to: MONEY_QUOTES_ROUTE, icon: FileText };
/** Money's items that show even when Money itself is hidden from this person (menu.ts `alone`). */
const QUOTES_ALONE: readonly string[] = ["money"];
/** Parts -> To buy (slice 5.7), right under Parts in the menu: every open to-buy line, by vendor. */
const TO_BUY_ITEM: MenuItem = { label: "To buy", to: inventoryPaths.toBuy, icon: ShoppingCart };

/** A module's screens, only while it is on for this business. */
function WhenOn({ modules, code, children }: { modules: readonly MyModule[]; code: string; children: ReactNode }) {
  return modules.some((m) => m.code === code) ? children : <Navigate to="/" replace />;
}
export function App() {
  const { state, signOut, refreshSetup } = useSession();
  const navigate = useNavigate();
  const signedIn = state.status === "signed-in" ? state : null;
  const isAdmin = signedIn?.me.role === "owner";
  const location = useLocation();
  const deviceOnline = useSyncExternalStore(subscribe, () => getSnapshot().online);
  const offline = Boolean(signedIn?.offline) || !deviceOnline;
  // Settings (slice 5.4): an admin, or someone with `vendors` (lib/settings.ts).
  const settings = useSettingsOffer(signedIn?.me.role);
  // Money -> Quotes (slice 5.5): `quotes` and "Quotes required" (lib/quotes.ts); asked again on
  // leaving Money settings, where "Quotes required" is changed. Kept offline like Money (audit C10:
  // nobody loses an item offline that they have online).
  const quotes = useQuotesOffer(signedIn?.me.role, location.pathname === MONEY_SETTINGS_ROUTE);
  // Parts -> To buy (slice 5.7): `buy` (lib/buy.ts); under Parts, so the add-on off hides it too.
  const buy = useBuyOffer(signedIn?.me.role);
  // The modules' items come only from foundation_my_modules() (src/components/app/menu.ts).
  const menu = useMemo(
    () =>
      buildMenu(
        signedIn?.modules ?? [],
        isAdmin,
        offline ? OFFLINE_HOMES : MODULE_HOMES,
        signedIn?.me.role,
        settings.any,
        { ...(quotes ? { money: [QUOTES_ITEM] } : {}), ...(buy ? { inventory: [TO_BUY_ITEM] } : {}) },
        // Quotes follows `quotes`, not Money's 'billing' (explore phase 5 #1): it stays with Money hidden.
        QUOTES_ALONE,
      ),
    [signedIn?.modules, isAdmin, offline, signedIn?.me.role, settings.any, quotes, buy],
  );

  // The kiosk (slice 6.2): before the session is even looked at, so no sign-in is ever asked for.
  if (location.pathname === KIOSK_ROUTE) return <KioskPage />;

  if (state.status === "loading") {
    return (
      <SignedOutFrame>
        <FormPage title="Loading">
          <FormMessage>Loading…</FormMessage>
        </FormPage>
      </SignedOutFrame>
    );
  }

  // Signed out: only these three routes exist. Every other address (Home, Setup, Business
  // details, a module page) goes to Sign in, so nothing is reachable without signing in.
  if (state.status === "signed-out") {
    return (
      <SignedOutFrame>
        <Routes>
          <Route path="/sign-in" element={<SignIn />} />
          <Route path="/forgot-password" element={<ForgotPassword />} />
          <Route path="/set-password" element={<SetPassword />} />
          <Route path="*" element={<Navigate to={signInFrom(location.pathname, location.search)} replace />} />
        </Routes>
      </SignedOutFrame>
    );
  }

  const { me, setup, modules } = state;
  return (
    <AppFrame user={me} menu={menu}>
      <Routes>
        <Route path="/" element={<Home me={me} unfinished={setupUnfinished(setup)} onSignOut={signOut} />} />
        <Route path="/sign-in" element={<Navigate to={afterSignIn(location.search)} replace />} />
        <Route path="/setup" element={<SetupList steps={setup} isAdmin={isAdmin} />} />
        {/* Foundation's screen; it refuses non-admins itself, and the database is the real lock. */}
        <Route
          path={BUSINESS_DETAILS_ROUTE}
          element={
            <BusinessDetails
              onSaved={() => {
                void refreshSetup().finally(() => void navigate("/setup"));
              }}
            />
          }
        />
        {/* Settings, Permissions (Phase 5 slice 5.1): foundation's screen, admin only by itself; the database is the real lock. */}
        <Route path={ROLE_PERMISSIONS_ROUTE} element={<RolePermissions />} />
        {/* Settings, Work orders (Phase 5 slice 5.2): admin only by itself; jobs_set_work_orders_on is the real lock. */}
        <Route path={WORK_ORDERS_SETTING_ROUTE} element={<WorkOrdersSetting />} />
        {/* Settings (slice 5.4): the links this person may use; nobody with none of them gets it. */}
        <Route path={SETTINGS_ROUTE} element={<Settings offer={settings} />} />
        <Route
          path="/m/people/*"
          element={
            <WhenOn modules={modules} code="people">
              <PeopleRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/jobs/*"
          element={
            <WhenOn modules={modules} code="jobs">
              <JobsRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/scheduling/*"
          element={
            <WhenOn modules={modules} code="scheduling">
              <SchedulingRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/inventory/*"
          element={
            <WhenOn modules={modules} code="inventory">
              <InventoryRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/manufacturing/*"
          element={
            <WhenOn modules={modules} code="manufacturing">
              <ManufacturingRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/manuals/*"
          element={
            <WhenOn modules={modules} code="manuals">
              <ManualsRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/stations/*"
          element={
            <WhenOn modules={modules} code="stations">
              <StationsRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/money/*"
          element={
            <WhenOn modules={modules} code="money">
              <MoneyRoutes />
            </WhenOn>
          }
        />
        <Route
          path="/m/ai/*"
          element={
            <WhenOn modules={modules} code="ai">
              <AiRoutes />
            </WhenOn>
          }
        />
        {customersRoutes.map((r) => (
          <Route
            key={r.path}
            path={r.path}
            element={
              <WhenOn modules={modules} code="customers">
                {/* Settings, Vendors (slice 5.4): only with `vendors`; anyone else goes Home. */}
                {r.path.startsWith(VENDORS_ROUTE) && !settings.mayVendors ? <Navigate to="/" replace /> : r.element}
              </WhenOn>
            }
          />
        ))}
        <Route path="/m/:code" element={<ModulePage modules={modules} homes={MODULE_HOMES} />} />
        <Route path="/set-password" element={<SetPassword />} />
        {/* An unknown address says so, with a link Home (explore phase 5 #19). */}
        <Route path="*" element={<NotFound />} />
      </Routes>
    </AppFrame>
  );
}