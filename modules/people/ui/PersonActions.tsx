import { useRef, useState, type ReactNode } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { noteCancelledInvite } from "./cancelledInvites";
import {
  cancelInvite,
  loadOpenWorkOrders,
  loadPlanOverSentence,
  Refused,
  resendInvite,
  setPersonRole,
  setPersonStatus,
  type Person,
} from "./data";
import { OverPlanBox } from "./OverPlanBox";
import { paths } from "./paths";
import {
  cancelInviteQuestion,
  canCancelInvite,
  INVITE_ROLES,
  personActions,
  roleProblem,
  roleSavedWords,
  statusSavedWords,
  turnOffWarning,
  turnOnOverPlanWords,
} from "./permissionsRules";

/**
 * The Person page actions (SPEC "Phase 5, slice 5.1": Change role, Turn off, Turn back on, Send
 * invite again). Admin only, not on their own page (`personActions`). Change role and Turn off ask
 * first; Turn back on and Send invite again just do it. Change role starts on the current role, and
 * with that still chosen it says "Pick a different role." and saves nothing. Each goes through
 * foundation, which checks again (admin, same business, the last admin, the plan's people limit)
 * and answers in its own words, shown as they come. After a change the page reloads and one line says what happened.
 * Cancel invite (slice 5.10) asks first, then goes back to the People list, which says it's done.
 * Turn back on past the plan's limit is saved and a yellow box says so (slice 5.10).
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
  const [asking, setAsking] = useState<"role" | "off" | "cancel" | null>(null);
  const [role, setRole] = useState(person?.role ?? "");
  const [roleError, setRoleError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [done, setDone] = useState<{ id: string; words: string; overPlan?: string | null } | null>(null);
  /** The Turn off box's count: "checking", a number, or null when it couldn't be read. */
  const [openWork, setOpenWork] = useState<number | null | "checking">("checking");
  /** Only the newest check sets the count (an older, slower answer is dropped). */
  const lastCheck = useRef(0);
  const navigate = useNavigate();
  const screen = "Person";
  if (!person) return { buttons: null, dialog: null, notice: null };
  const actions = personActions(me, person);

  type Done = { words: string; overPlan?: string | null };
  const run = async (code: string, work: () => Promise<Done>) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      const d = await work();
      await reload();
      setAsking(null);
      setDone({ id: person.id, ...d });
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

  const changeRole = async () => {
    const problem = roleProblem(person.role, role);
    setRoleError(problem);
    if (problem) {
      setError(null);
      return;
    }
    await run("PERSON-ROLE", async () => {
      await setPersonRole(person.id, role);
      return { words: roleSavedWords(person.fullName, role) };
    });
  };
  const turn = (status: "active" | "disabled", code: string) =>
    run(code, async () => {
      const words = statusSavedWords(person.fullName, await setPersonStatus(person.id, status));
      if (status !== "active") return { words };
      // Slice 5.10: saved even past the plan; then foundation's sentence, or say it couldn't be read.
      const sentence = await loadPlanOverSentence().catch(() => "unknown" as const);
      return { words, overPlan: turnOnOverPlanWords(sentence) };
    });
  const resend = () => run("PERSON-RESEND", async () => ({ words: await resendInvite(person.id, person.fullName) }));
  const cancel = async () => {
    if (busy) return;
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      const words = await cancelInvite(person.id, person.fullName);
      if (me) noteCancelledInvite(me.userId, person.id);
      // The person is gone: back to the list, which says so.
      void navigate(paths.people, { state: { notice: words } });
    } catch (e) {
      setError(
        e instanceof Refused
          ? makeError(e.message, "PERSON-CANCEL-REFUSED", screen, business)
          : makeError(CANT_REACH_MESSAGE, "PERSON-CANCEL", screen, business),
      );
      setBusy(false);
    }
  };

  const open = (what: "role" | "off" | "cancel") => {
    setError(null);
    setDone(null);
    setRole(person.role);
    setRoleError(null);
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
        {canCancelInvite(me, person) ? (
          <Button variant="neutral" disabled={busy} onClick={() => open("cancel")}>
            Cancel invite
          </Button>
        ) : null}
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
          error={roleError}
          onChange={(e) => {
            setRole(e.target.value);
            setRoleError(null);
          }}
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
    ) : asking === "cancel" ? (
      <ConfirmDialog
        title={cancelInviteQuestion(person.fullName).title}
        message={cancelInviteQuestion(person.fullName).message}
        confirmLabel="Cancel invite"
        busyLabel="Cancelling…"
        cancelLabel="Keep invite"
        busy={busy}
        onConfirm={() => void cancel()}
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
      <>
        <p role="status" data-testid="person-action-done" className="m-0 text-body text-text">
          {done.words}
        </p>
        {done.overPlan ? <OverPlanBox words={done.overPlan} testId="person-over-plan" /> : null}
      </>
    ) : null;

  return { buttons, dialog, notice };
}
