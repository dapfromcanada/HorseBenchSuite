import { useCallback, useEffect, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage } from "@/components/app/FormPage";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { loadPermissions, Refused, setPermission, type Person } from "./data";
import {
  canSetPermissions,
  choiceFromValue,
  permDefaultLabel,
  permNote,
  permSavedWords,
  permValue,
  type PermRow,
} from "./permissionsRules";

/**
 * The "Permissions" tab of the Person page (SPEC "Phase 5, slice 5.1": Person page, Permissions
 * tab). Each permission: its plain label and a pick-one list, Default (on or off for their role),
 * On, Off. Only an admin changes it; the person, office and other readers see it read-only. Every
 * change is saved at once through foundation's function, then reloaded; saving says what the person
 * can do now ("Saved. Sam can now receive stock."); a refusal shows foundation's own sentence.
 */
export function PersonPermissions({ person, myRole, business }: { person: Person; myRole: string; business: string | null }) {
  const [rows, setRows] = useState<PermRow[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const admin = canSetPermissions(myRole);
  const first = person.fullName.split(" ")[0] || person.fullName;

  const fail = useCallback(
    (e: unknown, code: string) =>
      setError(
        e instanceof Refused
          ? makeError(e.message, `${code}-REFUSED`, "Person", business)
          : makeError(CANT_REACH_MESSAGE, code, "Person", business),
      ),
    [business],
  );

  const load = useCallback(async () => {
    try {
      const r = await loadPermissions(person.id);
      setRows(r);
      return r;
    } catch (e) {
      fail(e, "PERMS-LOAD");
      return null;
    }
  }, [person.id, fail]);

  useEffect(() => {
    setRows(null);
    setError(null);
    setSaved(null);
    void load();
  }, [load]);

  const change = async (row: PermRow, value: string) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    setSaved(null);
    try {
      await setPermission(person.id, row.permission, choiceFromValue(value));
      const after = await load();
      const now = after?.find((r) => r.permission === row.permission);
      if (now) setSaved(permSavedWords(first, now, now.allowed));
    } catch (e) {
      fail(e, "PERMS-SET");
      await load();
    } finally {
      setBusy(false);
    }
  };

  return (
    <div data-testid="person-permissions" className="flex flex-col gap-4">
      <FormMessage>
        {person.role === "owner"
          ? `${first} is an admin, so they can always do everything.`
          : admin
            ? `Choose what ${first} can do. Default follows their role.`
            : `What ${first} can do. Only an admin can change this.`}
      </FormMessage>
      {error ? <ErrorBox error={error} /> : null}
      {saved ? (
        <p role="status" data-testid="permissions-saved" className="m-0 text-body text-text">
          {saved}
        </p>
      ) : null}
      {rows === null ? null : (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {rows.map((r) => (
            <li key={r.permission} data-testid="permission-row" className="flex flex-col gap-1">
              <SelectField
                id={`perm-${r.permission}`}
                label={r.label}
                placeholder={permDefaultLabel(r)}
                options={[
                  { value: "on", label: "On" },
                  { value: "off", label: "Off" },
                ]}
                hint={permNote(r, first)}
                value={permValue(r)}
                disabled={!admin || !r.changeable || busy}
                onChange={(e) => void change(r, e.target.value)}
              />
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
