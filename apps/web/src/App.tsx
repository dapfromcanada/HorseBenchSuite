import { Navigate, Route, Routes } from "react-router";
import { AppFrame, SignedOutFrame } from "@/components/app/AppFrame";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { useSession } from "@/lib/session";
import { ForgotPassword } from "@/pages/ForgotPassword";
import { Home } from "@/pages/Home";
import { SetPassword } from "@/pages/SetPassword";
import { SignIn } from "@/pages/SignIn";

/**
 * Routing. Signed out: Sign in, Forgot password, Set password (an expired link lands here
 * signed out). Signed in: Home, and Set password (a working invite or reset link signs the
 * person in first). There is no "Create account" route anywhere (only approved accounts).
 */
export function App() {
  const { state, signOut } = useSession();

  if (state.status === "loading") {
    return (
      <SignedOutFrame>
        <FormPage title="Loading">
          <FormMessage>Loading…</FormMessage>
        </FormPage>
      </SignedOutFrame>
    );
  }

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

  const { me } = state;
  return (
    <AppFrame user={me}>
      <Routes>
        <Route path="/" element={<Home me={me} onSignOut={signOut} />} />
        <Route path="/set-password" element={<SetPassword />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </AppFrame>
  );
}
