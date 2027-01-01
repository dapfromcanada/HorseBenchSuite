import { useCallback, useState } from "react";
import { useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { loadPeople, saveError, setBadge, useLoad, useMe } from "./data";
import { paths } from "./paths";
import { badgeProblem, cleanBadge } from "./rules";

/** Set badge (Form): a person and their badge code. A new code replaces the person's old badge. */
export function BadgeForm() {
  const { business } = useMe();
  const navigate = useNavigate();
  const load = useCallback(() => loadPeople(), []);
  const { state } = useLoad(load, "BADGE-PEOPLE", "Set badge", "We couldn't find the people.");
  const [person, setPerson] = useState("");
  const [code, setCode] = useState("");
  const [touched, setTouched] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const problem = badgeProblem(code);

  const save = async () => {
    setTouched(true);
    if (problem || !person) return;
    setSaving(true);
    setError(null);
    const e = await setBadge(person, cleanBadge(code));
    setSaving(false);
    if (e) {
      setError(saveError(e, "badge", "BADGE-SET", "Set badge", business));
      return;
    }
    void navigate(paths.stations);
  };

  return (
    <FormPage
      title="Set badge"
      testId="screen-set-badge"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.stations)}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={saving}>
            {saving ? "Saving…" : "Save badge"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {state.status === "failed" ? <ErrorBox error={state.error} /> : null}
      <SelectField id="badge-person" label="Person (required)" placeholder="Choose a person" value={person}
        onChange={(e) => setPerson(e.target.value)}
        error={touched && !person ? "Choose a person." : undefined}
        options={state.status === "ready" ? state.data.map((p) => ({ value: p.user_id, label: p.full_name })) : []} />
      <Field id="badge-code" label="Badge code (required)" value={code} maxLength={40} onChange={(e) => setCode(e.target.value)}
        onBlur={() => setTouched(true)} hint="4 to 40 letters and digits" error={touched ? problem : null} />
    </FormPage>
  );
}
