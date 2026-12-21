import { useCallback, useEffect, useState } from "react";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";

export const WORK_ORDERS_SETTING_ROUTE = "/settings/work-orders";
const TITLE = "Work orders";
export const WORK_ORDERS_ADMIN_ONLY = "Only an admin can change the work orders setting. Ask your admin.";
export const WORK_ORDERS_INTRO =
  "With work orders on, a job can be split into work orders, each with its own day, supervisor and crew.";
export const WORK_ORDERS_LABEL = "Use work orders";
export const TIME_PER_PERSON_INTRO =
  "With time per person on, the supervisor's tablet asks for each person's time. Off, it asks for one total for the work order.";
export const TIME_PER_PERSON_LABEL = "Time per person";
export const WORK_ORDERS_SAVED = "Saved.";
const NOT_SAVED = "We couldn't save the setting. Try again.";

/**
 * The switches on this screen: jobs' functions (admin only, own business) and jobs' own refusal
 * sentence for each, shown as the database says it.
 */
const SWITCHES = [
  {
    key: "workOrders",
    id: "work-orders-on",
    label: WORK_ORDERS_LABEL,
    intro: WORK_ORDERS_INTRO,
    read: "jobs_work_orders_on",
    write: "jobs_set_work_orders_on",
    refused: "You can't change the work orders setting. Only an admin can.",
  },
  {
    key: "timePerPerson",
    id: "time-per-person-on",
    label: TIME_PER_PERSON_LABEL,
    intro: TIME_PER_PERSON_INTRO,
    read: "jobs_time_per_person_on",
    write: "jobs_set_time_per_person_on",
    refused: "You can't change the time per person setting. Only an admin can.",
  },
] as const;

type Key = (typeof SWITCHES)[number]["key"];
type Values = Record<Key, boolean>;
const ALL_ON: Values = { workOrders: true, timePerPerson: true };

type Loaded = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready" };

/**
 * Settings, Work orders. Slice 5.2 (oversight/SPEC_DRAFT_5_2_work_orders.md, "Screens"): the shop's
 * "Work orders" on or off, on by default. Slice 5.3 (SPEC_DRAFT_5_3_field_work.md, "Screens"): adds
 * "Time per person", on by default: on, the supervisor's tablet takes each person's time; off, one
 * total per work order. Admin only; anyone else sees WORK_ORDERS_ADMIN_ONLY. Each switch is read
 * and saved through jobs' own functions; only a changed one is saved, and "Saved." shows only
 * after reading every switch back. Reached from the Setup list's footer, beside Permissions.
 */
export function WorkOrdersSetting() {
  const { state } = useSession();
  const me = state.status === "signed-in" ? state.me : null;
  const business = me?.businessName ?? null;
  const isAdmin = me?.role === "owner";

  const [loaded, setLoaded] = useState<Loaded>({ status: "loading" });
  const [saved, setSaved] = useState<Values>(ALL_ON);
  const [values, setValues] = useState<Values>(ALL_ON);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const readSettings = async (): Promise<Values> => {
    const client = currentClient();
    if (!client) throw new Error("not connected");
    const out = { ...ALL_ON };
    for (const s of SWITCHES) {
      const { data, error: e } = await client.rpc(s.read);
      if (e) throw e;
      out[s.key] = data !== false;
    }
    return out;
  };

  const load = useCallback(async () => {
    setLoaded({ status: "loading" });
    try {
      const now = await readSettings();
      setSaved(now);
      setValues(now);
      setLoaded({ status: "ready" });
    } catch {
      setLoaded({ status: "failed", error: makeError(CANT_REACH_MESSAGE, "WO-LOAD", TITLE, business) });
    }
  }, [business]);

  useEffect(() => {
    if (isAdmin) void load();
  }, [isAdmin, load]);

  if (!isAdmin) {
    return (
      <FormPage title={TITLE} testId="screen-work-orders-setting">
        <FormMessage>{WORK_ORDERS_ADMIN_ONLY}</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "loading") {
    return (
      <FormPage title={TITLE} testId="screen-work-orders-setting">
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "failed") {
    return (
      <FormPage
        title={TITLE}
        testId="screen-work-orders-setting"
        actions={
          <Button variant="neutral" onClick={() => void load()}>
            Try again
          </Button>
        }
      >
        <ErrorBox error={loaded.error} />
      </FormPage>
    );
  }

  const save = async () => {
    if (busy) return;
    setNotice(null);
    setError(null);
    const changed = SWITCHES.filter((s) => values[s.key] !== saved[s.key]);
    if (changed.length === 0) {
      setNotice(WORK_ORDERS_SAVED);
      return;
    }
    setBusy(true);
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      for (const s of changed) {
        const { error: e } = await client.rpc(s.write, { is_on: values[s.key] });
        if (e) {
          const known = e.message === s.refused;
          setError(makeError(known ? s.refused : NOT_SAVED, known ? "WO-REFUSED" : `WO-${e.code ?? "FAILED"}`, TITLE, business));
          setSaved(await readSettings());
          return;
        }
      }
      const now = await readSettings();
      setSaved(now);
      if (SWITCHES.every((s) => now[s.key] === values[s.key])) setNotice(WORK_ORDERS_SAVED);
      else setError(makeError(NOT_SAVED, "WO-NOT-SAVED", TITLE, business));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "WO-NETWORK", TITLE, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={TITLE}
      testId="screen-work-orders-setting"
      onSubmit={() => void save()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
          {busy ? "Saving…" : "Save"}
        </Button>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {notice ? <FormMessage>{notice}</FormMessage> : null}
      {SWITCHES.map((s) => (
        <div key={s.key} className="flex flex-col gap-2">
          <p className="m-0 text-body text-text-muted">{s.intro}</p>
          <CheckboxField
            id={s.id}
            label={s.label}
            checked={values[s.key]}
            disabled={busy}
            onChange={(e) => {
              setNotice(null);
              const checked = e.target.checked;
              setValues((v) => ({ ...v, [s.key]: checked }));
            }}
          />
        </div>
      ))}
    </FormPage>
  );
}
