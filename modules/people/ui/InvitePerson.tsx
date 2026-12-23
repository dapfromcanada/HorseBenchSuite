import { useState } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { invitePerson, Refused } from "./data";
import { OverPlanBox } from "./OverPlanBox";
import { canInvite, INVITE_ROLES, inviteProblems, type InviteInput } from "./permissionsRules";
import { paths } from "./paths";
import { useMe } from "./useMatrix";

/**
 * Invite person (Form page, SPEC "Phase 5, slice 5.1": People, Invite person). Name, email, role;
 * admin only. Sent through foundation's invite-user, which checks everything again and answers
 * with a plain sentence: an email already used, "This email can't be invited..."; shown as they
 * come. After a sent invite the form empties, says who gets the email, and stays for the next one.
 * Past the plan's people limit the invite still goes through (slice 5.10) and a yellow box says
 * "Sam is invited. You now have 11 people; your plan covers 10. We'll contact you about your plan."
 */
export function InvitePerson() {
  const { me, business } = useMe();
  const navigate = useNavigate();
  const empty: InviteInput = { fullName: "", email: "", role: "" };
  const [input, setInput] = useState<InviteInput>(empty);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [sent, setSent] = useState<{ words: string; overPlan: string | null } | null>(null);
  const screen = "Invite person";

  if (!canInvite(me?.role)) {
    return (
      <FormPage title={screen} testId="screen-invite">
        <FormMessage>Only an admin can invite people.</FormMessage>
      </FormPage>
    );
  }
  const problems = inviteProblems(input);
  const show = (k: keyof InviteInput) => (touched ? (problems[k] ?? null) : null);
  const set = (k: keyof InviteInput, v: string) => {
    setSent(null);
    setInput((i) => ({ ...i, [k]: v }));
  };

  const send = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    setSent(null);
    const list = Object.values(problems);
    if (list.length > 0) {
      setError(makeError(`Fix these, then send again: ${list.join(" ")}`, "INVITE-CHECK", screen, business));
      return;
    }
    setBusy(true);
    try {
      setSent(await invitePerson(input));
      setInput(empty);
      setTouched(false);
    } catch (e) {
      setError(
        e instanceof Refused
          ? makeError(e.message, "INVITE-REFUSED", screen, business)
          : makeError(CANT_REACH_MESSAGE, "INVITE-SEND", screen, business),
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={screen}
      testId="screen-invite"
      onSubmit={() => void send()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.people)}>
            {sent ? "Back to people" : "Cancel"}
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Sending…" : "Send invite"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {sent ? (
        <p role="status" data-testid="invite-sent" className="m-0 text-body text-text">
          {sent.words}
        </p>
      ) : null}
      {sent?.overPlan ? <OverPlanBox words={sent.overPlan} testId="invite-over-plan" /> : null}
      <FormMessage>They get an email with a link to set their password. Until then they show as Invited.</FormMessage>
      <Field
        id="invite-name"
        label="Full name"
        autoComplete="off"
        error={show("fullName")}
        value={input.fullName}
        onChange={(e) => set("fullName", e.target.value)}
      />
      <Field
        id="invite-email"
        label="Email"
        type="email"
        autoComplete="off"
        error={show("email")}
        value={input.email}
        onChange={(e) => set("email", e.target.value)}
      />
      <SelectField
        id="invite-role"
        label="Role"
        placeholder="Choose a role"
        options={INVITE_ROLES}
        error={show("role")}
        value={input.role}
        onChange={(e) => set("role", e.target.value)}
      />
    </FormPage>
  );
}
