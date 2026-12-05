import { BUSINESS_DETAILS_ROUTE, BusinessDetails } from "@modules/foundation/ui";
import { useMemo } from "react";
import { Navigate, Route, Routes, useNavigate } from "react-router";
import { AppFrame, SignedOutFrame } from "@/components/app/AppFrame";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { buildMenu } from "@/components/app/menu";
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
 */
export function App() {
  const { state, signOut, refreshSetup } = useSession();
  const navigate = useNavigate();
  const signedIn = state.status === "signed-in" ? state : null;
  const isAdmin = signedIn?.me.role === "owner";
  // The menu comes only from foundation_my_modules() (src/components/app/menu.ts).
  const menu = useMemo(() => buildMenu(signedIn?.modules ?? [], isAdmin), [signedIn?.modules, isAdmin]);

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
        <Route path="/m/:code" element={<ModulePage modules={modules} />} />
        <Route path="/set-password" element={<SetPassword />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </AppFrame>
  );
}