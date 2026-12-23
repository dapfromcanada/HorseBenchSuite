import { useEffect, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadActivePeople, useBusiness, type WorkOrderPeople, type WorkOrderRow } from "./data";
import { CREW_WORDS, isCrewMessage } from "./rules";

/**
 * The Work order page's supervisor and crew picker (approved slice 5.2 spec: "supervisor, crew (add
 * and remove)"; overseer 2026-12-23, AUDIT_LOG P5-1). Shown by WorkOrderView only on an "ours" work
 * order that can still change, for people with 'schedule'. It calls scheduling's three functions:
 *
 *   scheduling_set_supervisor(work_order_id, user_id)   work order 2 and up; null takes them off
 *   scheduling_add_crew(work_order_id, user_id)
 *   scheduling_remove_person(work_order_id, user_id)
 *
 * Each returns the work order's warnings: they show in a yellow box under "Saved." (warn, never
 * block, as on the Schedule form). A refusal (out on a tablet, done, a person who can't be put on
 * it) shows in the red box in scheduling's own words. Work order 1's supervisor is the job's
 * assignment: it is changed with Schedule or Move on the Job page, so it has no supervisor picker.
 */
export function WorkOrderCrew({
  workOrder: w,
  people,
  title,
  onChanged,
}: {
  workOrder: WorkOrderRow;
  people: WorkOrderPeople | undefined;
  title: string;
  onChanged: () => void;
}) {
  const business = useBusiness();
  const [everyone, setEveryone] = useState<{ id: string; full_name: string }[] | null>(null);
  const [supervisorPick, setSupervisorPick] = useState("");
  const [crewPick, setCrewPick] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [warnings, setWarnings] = useState<string[] | null>(null);

  useEffect(() => {
    let live = true;
    loadActivePeople().then(
      (list) => {
        if (live) setEveryone(list);
      },
      () => {
        if (live) setError(makeError(CANT_REACH_MESSAGE, "WORK-ORDER-CREW-PEOPLE", title, business));
      },
    );
    return () => {
      live = false;
    };
  }, [title, business]);

  const supervisorId = people?.supervisor_id ?? null;
  const supervisorName = people?.supervisor_name ?? null;
  const crewIds = people?.crew_ids ?? [];
  const crewNames = people?.crew_names ?? [];
  const onIt = new Set([...(supervisorId ? [supervisorId] : []), ...crewIds]);
  const list = everyone ?? [];
  const supervisorOptions = list.filter((p) => p.id !== supervisorId).map((p) => ({ value: p.id, label: p.full_name }));
  const crewOptions = list.filter((p) => !onIt.has(p.id)).map((p) => ({ value: p.id, label: p.full_name }));
  const loading = everyone === null;

  const call = async (fn: "scheduling_set_supervisor" | "scheduling_add_crew" | "scheduling_remove_person", userId: string | null, code: string) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    setWarnings(null);
    try {
      const { data, error: e } = await db().rpc(fn, { work_order_id: w.id, user_id: userId });
      if (e) {
        setError(
          isCrewMessage(e.message)
            ? makeError(e.message, `${code}-REFUSED`, title, business)
            : makeError("We couldn't save the work order's people. Try again.", `${code}-${e.code ?? "FAILED"}`, title, business),
        );
        return;
      }
      setWarnings(Array.isArray(data) ? (data as string[]) : []);
      setSupervisorPick("");
      setCrewPick("");
      onChanged();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, title, business));
    } finally {
      setBusy(false);
    }
  };

  const pickFirst = (code: string) => setError(makeError(CREW_WORDS.pickFirst, `${code}-CHECK`, title, business));

  return (
    <section data-testid="work-order-crew" className="flex flex-col gap-4 rounded-control border border-border p-4">
      <h2 className="m-0 text-h3 font-semibold text-text">{CREW_WORDS.heading}</h2>
      {error ? <ErrorBox error={error} /> : null}
      {warnings ? (
        <div data-testid="work-order-crew-saved" role="status" className="flex flex-col gap-1 rounded-control bg-warning-bg p-4 text-body text-warning-text">
          <p className="m-0 font-semibold">{CREW_WORDS.saved}</p>
          {warnings.map((m) => (
            <p key={m} className="m-0">
              {m.startsWith("Warning:") ? m : `Warning: ${m}`}
            </p>
          ))}
        </div>
      ) : null}

      <div className="flex flex-col gap-2">
        <p className="m-0 text-body text-text">
          {CREW_WORDS.supervisor}: <span data-testid="work-order-crew-supervisor">{supervisorName ?? CREW_WORDS.nobody}</span>
        </p>
        {w.number === 1 ? (
          <p className="m-0 text-small text-muted">{CREW_WORDS.workOrderOne}</p>
        ) : (
          <div className="flex flex-wrap items-end gap-2">
            <div className="w-full sm:w-auto">
              <SelectField
                id="work-order-supervisor"
                label={supervisorId ? CREW_WORDS.changeSupervisor : CREW_WORDS.setSupervisor}
                placeholder={loading ? "Loading…" : CREW_WORDS.choose}
                options={supervisorOptions}
                value={supervisorPick}
                onChange={(e) => setSupervisorPick(e.target.value)}
              />
            </div>
            <Button
              variant="main"
              disabled={busy}
              onClick={() =>
                supervisorPick ? void call("scheduling_set_supervisor", supervisorPick, "WORK-ORDER-SUPERVISOR") : pickFirst("WORK-ORDER-SUPERVISOR")
              }
            >
              {busy ? CREW_WORDS.saving : supervisorId ? CREW_WORDS.changeSupervisor : CREW_WORDS.setSupervisor}
            </Button>
            {supervisorId ? (
              <Button variant="neutral" disabled={busy} onClick={() => void call("scheduling_set_supervisor", null, "WORK-ORDER-SUPERVISOR")}>
                {CREW_WORDS.removeSupervisor}
              </Button>
            ) : null}
          </div>
        )}
      </div>

      <div className="flex flex-col gap-2">
        <p className="m-0 text-body text-text">Crew</p>
        {crewIds.length ? (
          <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="work-order-crew-list">
            {crewIds.map((id, i) => (
              <li key={id} data-testid="work-order-crew-person" className="flex items-center justify-between gap-2">
                <span>{crewNames[i] || "Someone"}</span>
                <Button
                  variant="neutral"
                  disabled={busy}
                  aria-label={`${CREW_WORDS.remove} ${crewNames[i] || "this person"}`}
                  onClick={() => void call("scheduling_remove_person", id, "WORK-ORDER-CREW-REMOVE")}
                >
                  {CREW_WORDS.remove}
                </Button>
              </li>
            ))}
          </ul>
        ) : (
          <p className="m-0 text-body text-muted">{CREW_WORDS.noCrew}</p>
        )}
        <div className="flex flex-wrap items-end gap-2">
          <div className="w-full sm:w-auto">
            <SelectField
              id="work-order-crew-add"
              label={CREW_WORDS.addToCrew}
              placeholder={loading ? "Loading…" : CREW_WORDS.choose}
              options={crewOptions}
              value={crewPick}
              onChange={(e) => setCrewPick(e.target.value)}
            />
          </div>
          <Button
            variant="main"
            disabled={busy}
            onClick={() => (crewPick ? void call("scheduling_add_crew", crewPick, "WORK-ORDER-CREW-ADD") : pickFirst("WORK-ORDER-CREW-ADD"))}
          >
            {busy ? CREW_WORDS.saving : CREW_WORDS.addPerson}
          </Button>
        </div>
      </div>
    </section>
  );
}
