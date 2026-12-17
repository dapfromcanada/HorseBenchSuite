import { useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, connect, connectFor, LookupError, mode, NOT_ACTIVE_MESSAGE } from "@/lib/supabase";

const SCREEN = "Sign in";

/**
 * Sign in (modules/foundation/SPEC.md, "Screens"): email, password, "Sign in". Wrong email or
 * password: "Email or password is wrong." A "Forgot password?" link. No "Create account".
 * Empty email or password: "Enter your email and password." (E14, new words for Derek).
 * A notice from the session: "We can't reach the server" has the code SIGNIN-NETWORK (E4); a
 * refused account SIGNIN-ACCOUNT-OFF.
 * Hosted: asks directory_lookup(email) first and signs in at the address it gives; a business that
 * isn't active stops here. Self-hosted: straight to the settings' database, no lookup.
 */
export function SignIn() {
  const navigate = useNavigate();
  const { state, clearNotice } = useSession();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const notice = state.status === "signed-out" ? state.notice : null;
  const configured = mode.kind !== "broken";
  const shown: AppError | null = !configured
    ? makeError("This app isn't set up yet: its connection settings are missing. Tell HorseBenchSuite.", "CONFIG-MISSING", SCREEN)
    : (error ?? (notice ? makeError(notice, notice === CANT_REACH_MESSAGE ? "SIGNIN-NETWORK" : "SIGNIN-ACCOUNT-OFF", SCREEN) : null));

  const signIn = async () => {
    if (busy) return;
    clearNotice();
    setError(null);
    if (!email.trim() || !password) {
      setError(makeError("Enter your email and password.", "SIGNIN-EMPTY", SCREEN));
      return;
    }
    setBusy(true);
    try {
      let client;
      if (mode.kind === "hosted") {
        const found = await connectFor(email.trim());
        if ("stopped" in found) {
          setError(makeError(NOT_ACTIVE_MESSAGE, "SIGNIN-NOT-ACTIVE", SCREEN));
          return;
        }
        client = found.client;
      } else if (mode.kind === "self-hosted") {
        client = connect(mode.url, mode.key, null);
      } else {
        return;
      }
      const { error: e } = await client.auth.signInWithPassword({ email: email.trim(), password });
      if (e) {
        const wrong = e.code === "invalid_credentials" || e.status === 400;
        setError(
          wrong
            ? makeError("Email or password is wrong.", "SIGNIN-WRONG", SCREEN)
            : makeError("We couldn't sign you in. Try again in a minute.", `SIGNIN-${e.code ?? e.status ?? "FAILED"}`, SCREEN),
        );
      }
      // Success: the session listener loads the account; the router moves on from here.
    } catch (e) {
      setError(makeError(CANT_REACH_MESSAGE, e instanceof LookupError ? `SIGNIN-${e.code}` : "SIGNIN-NETWORK", SCREEN));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title="Sign in"
      testId="screen-sign-in"
      onSubmit={() => void signIn()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy || !configured}>
          Sign in
        </Button>
      }
    >
      {shown ? <ErrorBox error={shown} /> : null}
      <Field
        id="email"
        label="Email"
        type="email"
        autoComplete="username"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
      />
      <Field
        id="password"
        label="Password"
        type="password"
        autoComplete="current-password"
        value={password}
        onChange={(e) => setPassword(e.target.value)}
      />
      <div>
        <Button variant="link" onClick={() => void navigate("/forgot-password")}>
          Forgot password?
        </Button>
      </div>
    </FormPage>
  );
}
