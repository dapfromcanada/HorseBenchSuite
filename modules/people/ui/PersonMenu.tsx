import { useCallback, useEffect, useState } from "react";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { loadPersonMenu, Refused, resetPersonMenu, setPersonMenu, type Person } from "./data";
import { hasMenuChoices, menuNote, type MenuRow } from "./peopleRules";

/**
 * The "Menu" section of the Person page (foundation SPEC "Menu per person"; admin only, the page
 * shows the tab to admins alone). One tick box per module that is on and built for the business,
 * the role default named under each, and "Back to role defaults". An admin's rows and a tech's
 * Money row are shown but can't change, with foundation's reason. Every change is saved at once
 * through foundation's functions; a refusal shows foundation's own sentence.
 *
 * The menu is tidiness, not a lock: the intro says so, so no one reads it as taking access away.
 */
export function PersonMenu({ person, business }: { person: Person; business: string | null }) {
  const [rows, setRows] = useState<MenuRow[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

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
      setRows(await loadPersonMenu(person.id));
    } catch (e) {
      fail(e, "MENU-LOAD");
    }
  }, [person.id, fail]);

  useEffect(() => {
    setRows(null);
    setError(null);
    void load();
  }, [load]);

  const save = async (code: string, work: () => Promise<void>) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      await work();
      await load();
    } catch (e) {
      fail(e, code);
    } finally {
      setBusy(false);
    }
  };

  const first = person.fullName.split(" ")[0] || person.fullName;
  return (
    <div data-testid="person-menu" className="flex flex-col gap-4">
      <FormMessage>
        {`Choose what ${first} sees in the menu. This only tidies the menu: it doesn't give or take away access to anything.`}
      </FormMessage>
      {error ? <ErrorBox error={error} /> : null}
      {rows === null ? null : rows.length === 0 ? (
        <FormMessage>No modules are turned on for this business.</FormMessage>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {rows.map((r) => {
            const id = `menu-${r.moduleCode}`;
            return (
              <li key={r.moduleCode} data-testid="menu-row" className="flex flex-col gap-1">
                <CheckboxField
                  id={id}
                  label={r.name}
                  checked={r.shown}
                  disabled={!r.changeable || busy}
                  aria-describedby={`${id}-note`}
                  onChange={(e) => {
                    const shown = e.target.checked;
                    void save("MENU-SET", () => setPersonMenu(person.id, r.moduleCode, shown));
                  }}
                />
                <p id={`${id}-note`} className="m-0 pl-9 text-note text-text-muted">
                  {menuNote(r)}
                </p>
              </li>
            );
          })}
        </ul>
      )}
      {rows && rows.some((r) => r.changeable) ? (
        <div>
          <Button
            variant="neutral"
            disabled={busy || !hasMenuChoices(rows)}
            onClick={() => void save("MENU-RESET", () => resetPersonMenu(person.id))}
          >
            Back to role defaults
          </Button>
        </div>
      ) : null}
    </div>
  );
}
