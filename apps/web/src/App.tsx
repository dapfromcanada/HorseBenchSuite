import { CUSTOMERS_ROUTE, customersRoutes } from "@modules/customers/ui";
import { BUSINESS_DETAILS_ROUTE, BusinessDetails } from "@modules/foundation/ui";
import { JobsRoutes } from "@modules/jobs/ui";
import { PeopleRoutes } from "@modules/people/ui";
import { SchedulingRoutes } from "@modules/scheduling/ui";
import { useMemo, type ReactNode } from "react";
import { Navigate, Route, Routes, useNavigate } from "react-router";
import { AppFrame, SignedOutFrame } from "@/components/app/AppFrame";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { buildMenu, type MyModule } from "@/components/app/menu";
import { InventoryRoutes, MoneyRoutes } from "@/lib/module-routes";
import { setupUnfinished, useSession } from "@/lib/session";
import { ForgotPassword } from "@/pages/ForgotPassword";
import { Home } from "@/pages/Home";
import { ModulePage } from "@/pages/ModulePage";
import { SetPassword } from "@/pages/SetPassword";
import { SetupList } from "@/pages/SetupList";
import { SignIn } from "@/pages/SignIn";

/**
 * Routing. Signed out: Sign in, Forgot password, Set password (an expired link lands here
 * signed out). Signed in: Home, Setup (admin), Business details (foundation's screen, the
 * route its setup step names), a page per module that is on, and Set password (a working
 * invite or reset link signs the person in first). There is no "Create account" route anywhere (only approved accounts).
 *
 * Module screens come from each module's `ui/` (@modules/<name>/ui), signed in only, and only
 * while that module is on for the business (otherwise back to Home). Each screen limits itself by
 * role; the database is the real lock.
 *   people     everything under /m/people (its own <Routes>)
 *   customers  its 11 routes (/customers, /sites/..., /equipment/...)
 *   jobs       everything under /m/jobs (Jobs, Job, Add/Edit job, Mark done, Job types)
 *   scheduling everything under /m/scheduling (Schedule / My schedule by role, Schedule a job)
 *   inventory  everything under /m/inventory (Parts, Part, Add/Edit part, Stock locations)
 *   money      everything under /m/money (Invoices, Invoice, lines, Record payment, Print, Money settings)
 * inventory and money are mounted once their ui/index.tsx exports the routes (src/lib/module-routes.ts).
 */

/**
 * Where a module's menu item goes when the module's list isn't at /m/<code>. Routes only: which
 * items the menu shows still comes from foundation_my_modules() alone.
 */
const MODULE_HOMES: Readonly<Record<string, string>> = { customers: CUSTOMERS_ROUTE };

/** A module's screens, only while it is on for this business. */
function WhenOn({ modules, code, children }: { modules: readonly MyModule[]; code: string; children: ReactNode }) {
  return modules.some((m) => m.code === code) ? children : <Navigate to="/" replace />;
}
export function App() {
  const { state, signOut, refreshSetup } = useSession();
  const navigate = useNavigate();
  const signedIn = state.status === "signed-in" ? state : null;
  const isAdmin = signedIn?.me.role === "owner";
  // The menu comes only from foundation_my_modules() (src/components/app/menu.ts).
  const menu = useMemo(() => buildMenu(signedIn?.modules ?? [], isAdmin, MODULE_HOMES), [signedIn?.modules, isAdmin]);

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
          <Route path="*" element={<Navigate to="/sign-in" replace />} />
        </Routes>
      </SignedOutFrame>
    );
  }

  const { me, setup, modules } = state;
  return (
    <AppFrame user={me} menu={menu}>
      <Routes>
        <Route path="/" element={<Home me={me} unfinished={setupUnfinished(setup)} onSignOut={signOut} />} />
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
        {InventoryRoutes ? (
          <Route
            path="/m/inventory/*"
            element={
              <WhenOn modules={modules} code="inventory">
                <InventoryRoutes />
              </WhenOn>
            }
          />
        ) : null}
        {MoneyRoutes ? (
          <Route
            path="/m/money/*"
            element={
              <WhenOn modules={modules} code="money">
                <MoneyRoutes />
              </WhenOn>
            }
          />
        ) : null}
        {customersRoutes.map((r) => (
          <Route
            key={r.path}
            path={r.path}
            element={
              <WhenOn modules={modules} code="customers">
                {r.element}
              </WhenOn>
            }
          />
        ))}
        <Route path="/m/:code" element={<ModulePage modules={modules} homes={MODULE_HOMES} />} />
        <Route path="/set-password" element={<SetPassword />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </AppFrame>
  );
}