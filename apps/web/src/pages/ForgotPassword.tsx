import { useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE, connect, connectFor, LookupError, mode } from "@/lib/supabase";

const SCREEN = "Forgot password";
export const SENT_MESSAGE = "If that email has an account, we sent a reset link.";

/**
 * Forgot password (modules/foundation/SPEC.md, "Screens"): email, "Send reset link". Always says
 * the same thing afterwards, so the screen never tells anyone who has an account. Only a
 * failure to reach the server is shown as an error (it says nothing about the email). An empty
 * email box sends nothing and says "Enter your email." (RESET-EMPTY).
 * Hosted: directory_lookup(email) first, then the reset is asked of that business's database;
 * a business that isn't active gets no email but the same words. Self-hosted: no lookup.
 */
export function ForgotPassword() {
  const navigate = useNavigate();
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [sent, setSent] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const send = async () => {
    if (busy) return;
    setError(null);
    if (!email.trim()) {
      // Nothing is sent, so nothing to hide: say what's missing (X9, DECISIONS 2026-12-18).
      setSent(false);
      setError(makeError("Enter your email.", "RESET-EMPTY", SCREEN));
      return;
    }
    setBusy(true);
    try {
      let client;
      if (mode.kind === "hosted") {
        const found = await connectFor(email.trim());
        if ("stopped" in found) {
          setSent(true);
          return;
        }
        client = found.client;
      } else if (mode.kind === "self-hosted") {
        client = connect(mode.url, mode.key, null);
      } else {
        return;
      }
      // The link carries no database address: the app finds it again from the email inside the
      // link's token (src/lib/link.ts, src/lib/supabase.ts).
      const redirectTo = `${window.location.origin}/set-password?kind=reset`;
      const { error: e } = await client.auth.resetPasswordForEmail(email.trim(), { redirectTo });
      // Rate limits and unknown emails look the same as success on purpose.
      if (e && (e.status ?? 0) >= 500) {
        setError(makeError("We couldn't send the link. Try again in a minute.", `RESET-${e.code ?? e.status}`, SCREEN));
      } else {
        setSent(true);
      }
    } catch (e) {
      setError(makeError(CANT_REACH_MESSAGE, e instanceof LookupError ? `RESET-${e.code}` : "RESET-NETWORK", SCREEN));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title="Forgot password"
      testId="screen-forgot-password"
      onSubmit={() => void send()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate("/sign-in")}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            Send reset link
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {sent ? <FormMessage>{SENT_MESSAGE}</FormMessage> : null}
      <Field
        id="email"
        label="Email"
        type="email"
        autoComplete="username"
        value={email}
        onChange={(e) => {
          setEmail(e.target.value);
          setSent(false);
        }}
      />
    </FormPage>
  );
}
