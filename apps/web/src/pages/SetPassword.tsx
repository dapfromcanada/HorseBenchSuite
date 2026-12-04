import { useState } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { arrivedWith, type LinkInfo } from "@/lib/link";
import { useSession } from "@/lib/session";
import { currentClient } from "@/lib/supabase";

const SCREEN = "Set password";
export const MIN_LENGTH = 10;
export const RESET_EXPIRED = "This link has expired. Ask for a new one.";
export const INVITE_EXPIRED = "This invite has expired. Ask your admin to send a new one.";

/**
 * Set password (modules/foundation/SPEC.md, "Screens"): reached from an invite email or a reset
 * email. New password twice (10 characters or more), "Save password", then signed in.
 * An old or used link: the reset or invite message from the spec. The link's age limit
 * (1 hour) is Supabase Auth's (supabase/config.jsonc, auth.email.otp_expiry).
 */
export function SetPassword({ link = arrivedWith }: { link?: LinkInfo }) {
  const navigate = useNavigate();
  const { state } = useSession();
  const [password, setPassword] = useState("");
  const [again, setAgain] = useState("");
  const [touched, setTouched] = useState({ password: false, again: false });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const business = state.status === "signed-in" ? state.me.businessName : null;
  const isInvite = link.type === "invite" || link.kind === "invite";
  const fromLink = link.type !== null && link.errorCode === null && state.status === "signed-in";

  const tooShort = password.length < MIN_LENGTH ? `Use ${MIN_LENGTH} characters or more.` : null;
  const mismatch = again !== password ? "The two passwords don't match." : null;

  if (!fromLink) {
    // A link for a business that isn't active (or a turned-off person) says so, not "expired".
    const notice = state.status === "signed-out" ? state.notice : null;
    const expired = notice
      ? makeError(notice, "SETPW-ACCOUNT", SCREEN, business)
      : makeError(isInvite ? INVITE_EXPIRED : RESET_EXPIRED, isInvite ? "INVITE-EXPIRED" : "RESET-EXPIRED", SCREEN, business);
    return (
      <FormPage
        title="Set password"
        testId="screen-set-password"
        actions={
          isInvite ? null : (
            <Button variant="neutral" onClick={() => void navigate("/forgot-password")}>
              Ask for a new link
            </Button>
          )
        }
      >
        <ErrorBox error={expired} />
      </FormPage>
    );
  }

  const save = async () => {
    if (busy) return;
    setTouched({ password: true, again: true });
    setError(null);
    if (tooShort || mismatch) return;
    setBusy(true);
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      const { error: e } = await client.auth.updateUser({ password });
      if (!e) {
        void navigate("/", { replace: true });
        return;
      }
      if (e.code === "weak_password") {
        setError(makeError(`Use ${MIN_LENGTH} characters or more.`, "SETPW-WEAK", SCREEN, business));
      } else if (e.code === "same_password") {
        setError(makeError("Choose a password you haven't used here before.", "SETPW-SAME", SCREEN, business));
      } else if (e.code === "session_expired" || e.code === "session_not_found" || e.status === 401) {
        setError(makeError(isInvite ? INVITE_EXPIRED : RESET_EXPIRED, "SETPW-SESSION", SCREEN, business));
      } else {
        setError(makeError("We couldn't save your password. Try again.", `SETPW-${e.code ?? e.status ?? "FAILED"}`, SCREEN, business));
      }
    } catch {
      setError(makeError("We can't reach the server. Check your connection and try again.", "SETPW-NETWORK", SCREEN, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title="Set password"
      testId="screen-set-password"
      onSubmit={() => void save()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
          {busy ? "Saving…" : "Save password"}
        </Button>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="new-password"
        label="New password"
        type="password"
        autoComplete="new-password"
        hint={`${MIN_LENGTH} characters or more.`}
        error={touched.password ? tooShort : null}
        value={password}
        onChange={(e) => setPassword(e.target.value)}
        onBlur={() => setTouched((t) => ({ ...t, password: true }))}
      />
      <Field
        id="new-password-again"
        label="New password again"
        type="password"
        autoComplete="new-password"
        error={touched.again ? mismatch : null}
        value={again}
        onChange={(e) => setAgain(e.target.value)}
        onBlur={() => setTouched((t) => ({ ...t, again: true }))}
      />
    </FormPage>
  );
}
