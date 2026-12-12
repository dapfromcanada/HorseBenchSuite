import { useCallback, useEffect, useState } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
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
      // Put back what the database holds; keep the refusal on screen if this fails too.
      try {
        setRows(await loadPersonMenu(person.id));
      } catch {
        /* the refusal above is already shown */
      }
    } finally {
      setBusy(false);
    }
  };

  const first = person.fullName.split(" ")[0] || person.fullName;
  return (
    <div data-testid="person-menu" className="flex flex-col gap-4">
      <FormMessage>
        {person.role === "owner"
          ? `${first} is an admin, so their menu always shows everything that's turned on.`
          : `Choose what ${first} sees in the menu. This only tidies the menu: it doesn't give or take away access to anything.`}
      </FormMessage>
      {error ? <ErrorBox error={error} /> : null}
      {rows === null ? null : rows.length === 0 ? (
        <FormMessage>No modules are turned on for this business.</FormMessage>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {rows.map((r) => {
            const id = `menu-${r.moduleCode}`;
            return (
              <li key={r.moduleCode} data-testid="menu-row" className="flex min-h-touch items-start gap-3">
                {/* The shared tick box (ChoiceFields' CheckboxField) has no line under it, so the
                    same input and label, with the note under the label. */}
                <input
                  id={id}
                  type="checkbox"
                  className="mt-1 size-6 shrink-0 accent-primary"
                  checked={r.shown}
                  disabled={!r.changeable || busy}
                  aria-describedby={`${id}-note`}
                  onChange={(e) => {
                    const shown = e.target.checked;
                    // Show the new tick at once; the reload after saving (or after a refusal)
                    // puts back what the database holds.
                    setRows((all) => all?.map((x) => (x.moduleCode === r.moduleCode ? { ...x, shown } : x)) ?? all);
                    void save("MENU-SET", () => setPersonMenu(person.id, r.moduleCode, shown));
                  }}
                />
                <div className="flex flex-col gap-1">
                  <Label htmlFor={id}>{r.name}</Label>
                  <p id={`${id}-note`} className="m-0 text-note text-text-muted">
                    {menuNote(r, first)}
                  </p>
                </div>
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
