import { useRef, useState, type ReactNode } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { loadOpenWorkOrders, Refused, resendInvite, setPersonRole, setPersonStatus, type Person } from "./data";
import {
  INVITE_ROLES,
  personActions,
  roleSavedWords,
  statusSavedWords,
  turnOffWarning,
} from "./permissionsRules";

/**
 * The Person page actions (SPEC "Phase 5, slice 5.1": Change role, Turn off, Turn back on, Send
 * invite again). Admin only, not on their own page (`personActions`). Change role and Turn off ask
 * first; Turn back on and Send invite again just do it. Each goes through foundation, which checks
 * again (admin, same business, the last admin, the plan's people limit) and answers in its own
 * words, shown as they come. After a change the page reloads and one line says what happened.
 * Turn off first counts the person's work orders that aren't done (slice 5.10 part G: allow and
 * warn) and names them in the box; if they can't be checked, the box says so.
 *
 * Returns the page's buttons, the open question (if any) and that line, for PersonPage to place.
 */
export function usePersonActions({
  person,
  me,
  business,
  reload,
}: {
  /** Undefined while the page loads or when the person isn't found: no buttons. */
  person: Person | undefined;
  me: { role: string; userId: string } | null | undefined;
  business: string | null;
  reload: () => Promise<unknown>;
}): { buttons: ReactNode; dialog: ReactNode; notice: ReactNode } {
  const [asking, setAsking] = useState<"role" | "off" | null>(null);
  const [role, setRole] = useState(person?.role ?? "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [done, setDone] = useState<{ id: string; words: string } | null>(null);
  /** The Turn off box's count: "checking", a number, or null when it couldn't be read. */
  const [openWork, setOpenWork] = useState<number | null | "checking">("checking");
  /** Only the newest check sets the count (an older, slower answer is dropped). */
  const lastCheck = useRef(0);
  const screen = "Person";
  if (!person) return { buttons: null, dialog: null, notice: null };
  const actions = personActions(me, person);

  const run = async (code: string, work: () => Promise<string>) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      const words = await work();
      await reload();
      setAsking(null);
      setDone({ id: person.id, words });
    } catch (e) {
      setError(
        e instanceof Refused
          ? makeError(e.message, `${code}-REFUSED`, screen, business)
          : makeError(CANT_REACH_MESSAGE, code, screen, business),
      );
    } finally {
      setBusy(false);
    }
  };

  const changeRole = () =>
    run("PERSON-ROLE", async () => {
      await setPersonRole(person.id, role);
      return roleSavedWords(person.fullName, role);
    });
  const turn = (status: "active" | "disabled", code: string) =>
    run(code, async () => statusSavedWords(person.fullName, await setPersonStatus(person.id, status)));
  const resend = () => run("PERSON-RESEND", () => resendInvite(person.id, person.fullName));

  const open = (what: "role" | "off") => {
    setError(null);
    setDone(null);
    setRole(person.role);
    setAsking(what);
    if (what === "off") {
      setOpenWork("checking");
      const ticket = ++lastCheck.current;
      loadOpenWorkOrders(person.id).then(
        (n) => {
          if (ticket === lastCheck.current) setOpenWork(n);
        },
        () => {
          if (ticket === lastCheck.current) setOpenWork(null);
        },
      );
    }
  };
  const checking = openWork === "checking";

  const buttons =
    actions.length === 0 ? null : (
      <>
        {actions.includes("resend") ? (
          <Button variant="neutral" disabled={busy} onClick={() => void resend()}>
            Send invite again
          </Button>
        ) : null}
        {actions.includes("on") ? (
          <Button variant="neutral" disabled={busy} onClick={() => void turn("active", "PERSON-ON")}>
            Turn back on
          </Button>
        ) : null}
        {actions.includes("off") ? (
          <Button variant="neutral" disabled={busy} onClick={() => open("off")}>
            Turn off
          </Button>
        ) : null}
        {actions.includes("role") ? (
          <Button variant="neutral" disabled={busy} onClick={() => open("role")}>
            Change role
          </Button>
        ) : null}
      </>
    );

  const dialog =
    asking === "role" ? (
      <ConfirmDialog
        title={`Change ${person.fullName}'s role?`}
        message="Their permissions follow the new role's defaults, plus any switches an admin has set for them."
        confirmLabel="Change role"
        busyLabel="Saving…"
        busy={busy}
        onConfirm={() => void changeRole()}
        onCancel={() => setAsking(null)}
      >
        <SelectField
          id="person-role"
          label="Role"
          placeholder="Choose a role"
          options={INVITE_ROLES}
          value={role}
          onChange={(e) => setRole(e.target.value)}
        />
        {error ? <ErrorBox error={error} /> : null}
      </ConfirmDialog>
    ) : asking === "off" ? (
      <ConfirmDialog
        title={`Turn off ${person.fullName}?`}
        message={checking ? `Checking ${person.fullName}'s work orders…` : turnOffWarning(person.fullName, openWork)}
        confirmLabel="Turn off"
        busyLabel={checking ? "Checking…" : "Turning off…"}
        busy={busy || checking}
        onConfirm={() => void turn("disabled", "PERSON-OFF")}
        onCancel={() => setAsking(null)}
      >
        {error ? <ErrorBox error={error} /> : null}
      </ConfirmDialog>
    ) : null;

  // A refusal from a button with no question (Turn back on, Send invite again) shows on the page.
  const notice =
    !asking && error ? (
      <ErrorBox error={error} />
    ) : done && done.id === person.id ? (
      <p role="status" data-testid="person-action-done" className="m-0 text-body text-text">
        {done.words}
      </p>
    ) : null;

  return { buttons, dialog, notice };
}
